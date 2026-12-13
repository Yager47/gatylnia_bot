require "rails_helper"

RSpec.describe Ai do
  around do |example|
    Dir.mktmpdir { |dir| @dir = dir; example.run }
  end

  def frame(name, bytes)
    File.join(@dir, name).tap { |path| File.binwrite(path, bytes) }
  end

  describe ".reply_in" do
    it "returns the content of the first choice" do
      completions = double(create: double(choices: [ double(message: double(content: "Ок")) ]))
      allow(OpenAiClient).to receive(:build).and_return(double(chat: double(completions: completions)))
      allow(described_class).to receive(:reply_in).and_call_original # the client is stubbed above

      expect(described_class.reply_in(create(:chat))).to eq("Ок")
      expect(completions).to have_received(:create).with(hash_including(model: OpenAiClient::CHAT_MODEL, verbosity: :low))
    end
  end

  describe ".compose" do
    it "sends the task after the persona and the chat's history" do
      chat = create(:chat)
      create(:message, chat: chat, content: "я сьогодні знову не в темп")
      completions = double(create: double(choices: [ double(message: double(content: "Анекдот")) ]))
      allow(OpenAiClient).to receive(:build).and_return(double(chat: double(completions: completions)))
      allow(described_class).to receive(:compose).and_call_original

      expect(described_class.compose(chat, "Розкажи анекдот")).to eq("Анекдот")
      expect(completions).to have_received(:create).with(hash_including(messages: satisfy { |messages|
        messages.first[:role] == "system" && messages.any? { |m| m[:content].to_s.include?("не в темп") } &&
          messages.last == { role: "system", content: "Розкажи анекдот" }
      }))
    end
  end

  describe ".skip?" do
    it "recognizes the skip word with stray case, spaces or punctuation" do
      expect([ "SKIP", " skip. ", "Skip!" ].map { |text| described_class.skip?(text) }).to all(be(true))
    end

    it "doesn't treat a real reply or nothing as a skip" do
      expect([ "Skip it, Сергію", "Ні", nil ].map { |text| described_class.skip?(text) }).to all(be(false))
    end
  end

  describe ".vision_message" do
    it "encodes every frame as a low-detail base64 image, in order" do
      message = described_class.send(:vision_message, "Іван надіслав кружочек", [ frame("a.jpg", "one"), frame("b.jpg", "two") ])
      urls = message[:content].select { |part| part[:type] == "image_url" }.map { |part| part[:image_url] }

      expect(message[:content].first).to eq({ type: "text", text: "Іван надіслав кружочек\nКадри з цього відео, по порядку:" })
      expect(urls).to eq([
        { url: "data:image/jpeg;base64,#{Base64.strict_encode64('one')}", detail: "low" },
        { url: "data:image/jpeg;base64,#{Base64.strict_encode64('two')}", detail: "low" }
      ])
    end
  end

  describe ".messages" do
    let(:chat) { create(:chat) }
    let(:petro) { create(:user, first_name: "Петро", last_name: nil) }
    let!(:video) { create(:message, chat: chat, user: petro, content: "Петро записав відео 10s.", created_at: 2.minutes.ago) }
    let!(:later_text) { create(:message, chat: chat, content: "а я вже пообідав", created_at: 1.minute.ago) }

    def messages(**options)
      described_class.send(:messages, chat, **options)
    end

    it "attaches the frames to the video message even when someone wrote after it" do
      result = messages(target: video, frame_paths: [ frame("a.jpg", "one") ])

      with_images = result.select { |message| message[:content].is_a?(Array) }
      expect(with_images.size).to eq(1)
      expect(with_images.first[:content].first[:text]).to start_with(video.ai_context)
      expect(result).to include({ role: "user", content: later_text.ai_context })
    end

    it "ends with a note naming the target, which may be skipped when it isn't for the bot" do
      note = messages(target: video, frame_paths: [ frame("a.jpg", "one") ]).last

      expect(note[:role]).to eq("system")
      expect(note[:content]).to start_with("Ти відповідаєш на повідомлення від Петро: \"Петро записав відео 10s.\". Воно не адресоване тобі")
      expect(note[:content]).to include("напиши рівно SKIP").and end_with("до 15 слів.")
    end

    it "says a message addressed to the bot must be answered, with no skip" do
      mention = create(:message, chat: chat, user: petro, content: "@test_bot ти де")

      content = messages(target: mention, frame_paths: []).last[:content]

      expect(content).to include("Воно адресоване тобі, тож відповідай.")
      expect(content).not_to include("SKIP")
    end

    it "lets a note say what to do with the target instead" do
      content = messages(target: video, frame_paths: [], note: "Підколи його.").last[:content]

      expect(content).to include("\"Петро записав відео 10s.\". Підколи його. Відповідь:")
      expect(content).not_to include("SKIP")
    end

    it "names the bot's latest replies in the note so it doesn't repeat them" do
      replies = [ "Король параші", "Тіряйся", "Йди мий руки", "Закрий єбало" ].map.with_index do |content, i|
        create(:message, chat: chat, role: :assistant, content: content, created_at: (50 - i).seconds.ago)
      end

      content = messages(target: later_text, frame_paths: []).last[:content]

      expect(content).to include(%(Твої останні відповіді: "Тіряйся", "Йди мий руки", "Закрий єбало". Не повторюй))
      expect(content).not_to include(replies.first.content)
      expect(content).to end_with("до 15 слів.")
    end

    it "calls members by their pseudonym in the history and the note, loading pseudonyms once" do
      ChatUser.create!(chat: chat, user: petro, pseudonym: "Сер Гатило")
      replied = create(:message, chat: chat, user: petro, content: "дай ритм", reply_to: video)

      queries_for_few = count_queries { messages(target: replied, frame_paths: []) }
      3.times { create(:message, chat: chat, user: create(:user)) }
      fresh = Chat.find(chat.id)

      result = described_class.send(:messages, fresh, target: replied, frame_paths: [])
      expect(result.map { |message| message[:content] }.join).to include("Сер Гатило: \"дай ритм\"", "[відповідь Сер Гатило → Сер Гатило:")
      expect(result.last[:content]).to start_with("Ти відповідаєш на повідомлення від Сер Гатило:")
      expect(count_queries { described_class.send(:messages, Chat.find(chat.id), target: replied, frame_paths: []) }).to eq(queries_for_few + 1) # + Chat.find
    end

    it "sends plain text history without a target" do
      result = messages(target: nil, frame_paths: [])

      expect(result.map { |message| message[:content] }).to all(be_a(String))
      expect(result.last).to eq({ role: "user", content: later_text.ai_context })
    end
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
