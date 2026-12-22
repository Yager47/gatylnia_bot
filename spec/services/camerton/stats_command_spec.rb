require "rails_helper"

RSpec.describe Camerton::StatsCommand do
  let(:chat) { create(:chat, camerton_enabled: true) }

  def command(text, reply_to_message: nil, user: nil)
    described_class.new(command: text, chat: chat, user: user, reply_to_message: reply_to_message).call
  end

  it "answers топ and дно, with or without a period" do
    expect(command("топ")).to start_with("🏆 Топ за весь час:")
    expect(command("дно")).to start_with("🗑 Дно за весь час:")
    expect(command("топ за тиждень")).to start_with("🏆 Топ за поточний тиждень:")
    expect(command("дно за місяць")).to start_with("🗑 Дно за поточний місяць:")
  end

  it "answers топ and дно for albums or songs, with or without a period" do
    expect(command("топ альбоми")).to start_with("🏆 Топ альбомів за весь час:")
    expect(command("дно пісні за місяць")).to start_with("🗑 Дно пісень за поточний місяць:")
    expect(command("топ за місяць альбоми")).to be_nil
    expect(command("топ за рік")).to be_nil
  end

  it "uses the Kyiv calendar for periods" do
    release = create(:release, :resolved)
    create(:release_share, chat: chat, release: release, shared_at: Time.zone.local(2026, 10, 1, 0, 30))
    create_list(:review, 2, chat: chat, release: release, score: 8)

    travel_to Time.zone.local(2026, 10, 13, 12) do
      expect(command("топ за місяць")).to include("Bohemian Rhapsody")
    end
  end

  it "answers артисти, суперечливі and статистика" do
    expect(command("артисти")).to start_with("🎤 Артисти:")
    expect(command("суперечливі")).to start_with("⚖️ Суперечливі:")
    expect(command("статистика")).to start_with("📊 Статистика Камертона:")
  end

  it "leaves unknown commands and periods to others" do
    expect(command("топ за вчора")).to be_nil
    expect(command("баланс")).to be_nil
  end

  it "answers nothing in a chat with Camerton off" do
    chat.update!(camerton_enabled: false)

    expect(command("топ")).to be_nil
  end

  describe "що переслухати" do
    let(:me) { create(:user, first_name: "Me", last_name: nil, chats: [ chat ]) }

    def ask(text)
      described_class.new(command: text, chat: chat, user: me).call
    end

    it "lists the asker's releases scored 8 to 10, as HTML, with \"шо\" too" do
      create(:review, chat: chat, user: me, release: create(:release, :resolved), score: 9)

      expect(ask("що переслухати")).to be_a(Response::Html).and have_attributes(text: start_with("🔁 Що переслухати:"))
      expect(ask("шо переслухати").text).to start_with("🔁 Що переслухати:")
    end

    it "keeps only albums or only songs" do
      expect(ask("що переслухати альбоми").text).to eq("🔁 Ще нема альбомів з оцінкою 8–10.")
      expect(ask("шо переслухати пісні").text).to eq("🔁 Ще нема пісень з оцінкою 8–10.")
    end

    it "keeps only a genre or artist, after the kind too" do
      expect(ask("шо переслухати  john   coltrane").text).to eq("🔁 Нема релізів з жанром чи артистом «john coltrane» з оцінкою 8–10.")
      expect(ask("що переслухати альбоми jazz").text).to eq("🔁 Нема альбомів з жанром чи артистом «jazz» з оцінкою 8–10.")
    end
  end

  describe "що послухати" do
    let(:me) { create(:user, first_name: "Me", last_name: nil, chats: [ chat ]) }
    let(:olya) { create(:user, first_name: "Olya", last_name: nil, username: "Olya", chats: [ chat ]) }

    before { create(:release_share, chat: chat, release: create(:release, :resolved), shared_at: 1.hour.ago) }

    def ask(text)
      described_class.new(command: text, chat: chat, user: me).call
    end

    it "lists the asker's releases to score, or another member's by @username, as HTML" do
      olya
      expect(ask("що послухати")).to be_a(Response::Html).and have_attributes(text: start_with("🎧 Що ще послухати — Me:"))
      expect(ask("що послухати @olya").text).to start_with("🎧 Що ще послухати — Olya:")
    end

    it "shows the skips left only on the asker's own list" do
      olya
      expect(ask("що послухати").text).to end_with("⏭ Пропусків лишилось цього місяця: 5/5")
      expect(ask("що послухати @olya").text).not_to include("Пропусків")
    end

    it "takes \"шо послухати\" as well" do
      olya
      expect(ask("шо послухати пісні @olya").text).to start_with("🎧 Що ще послухати — Olya (пісні):")
    end

    it "passes albums or songs, a genre or artist and a @username through, in that order" do
      olya
      expect(ask("що послухати альбоми").text).to start_with("🎧 Me (альбоми): усе вже оцінено.")
      expect(ask("що послухати пісні").text).to start_with("🎧 Що ще послухати — Me (пісні):")
      expect(ask("що послухати hip hop").text).to eq("🎧 Не знайшов у чаті релізів з жанром чи артистом «hip hop».")
      expect(ask("шо послухати john coltrane").text).to eq("🎧 Не знайшов у чаті релізів з жанром чи артистом «john coltrane».")
      expect(ask("що послухати альбоми jazz @olya").text).to eq("🎧 Не знайшов у чаті альбомів з жанром чи артистом «jazz».")
      expect(ask("що послухати пісні rock @olya").text).to start_with("🎧 Не знайшов у чаті пісень з жанром чи артистом «rock».")
    end

    it "leaves a genre with an @ in the middle to others" do
      expect(ask("що послухати rock @olya ще щось")).to be_nil
    end

    it "says when the username isn't in the chat" do
      expect(ask("що послухати @nobody")).to eq("Не знайшов @nobody у цьому чаті.")
    end
  end

  describe "оцінки" do
    let!(:share) { create(:release_share, chat: chat, release: create(:release, :resolved), telegram_message_id: 42, announcement_telegram_message_id: 43) }

    it "shows the card of the release replied to, through the link or the announcement" do
      expect(command("оцінки", reply_to_message: { message_id: 42 })).to start_with("🎵 Queen — Bohemian Rhapsody · пісня")
      expect(command("оцінки", reply_to_message: { message_id: 43 })).to start_with("🎵 Queen — Bohemian Rhapsody · пісня")
    end

    it "shows the card when replied to an older link the bot knows only from an import" do
      old_link = { message_id: 14_210, from: { id: 555, is_bot: false }, text: share.release.url }

      expect(command("оцінки", reply_to_message: old_link.with_indifferent_access)).to start_with("🎵 Queen — Bohemian Rhapsody · пісня")
    end

    it "lists an artist's scored releases when followed by a name, even in reply to a release" do
      create(:review, chat: chat, release: share.release, score: 8)

      [ command("оцінки queen"), command("оцінки  queen ", reply_to_message: { message_id: 42 }) ].each do |reply|
        expect(reply).to be_a(Response::Html)
        expect(reply.text).to start_with("🎤 Оцінки «queen»: 1 реліз, середня 8")
      end
    end

    it "lists only the asker's scores for мої оцінки, with or without a kind" do
      me = create(:user)
      create(:review, chat: chat, release: share.release, user: me, score: 9)
      create(:review, chat: chat, release: share.release, score: 3)

      expect(command("мої оцінки queen", user: me).text).to start_with("🎤 Твої оцінки «queen»: 1 реліз, середня 9")
      expect(command("мої оцінки пісні queen", user: me).text).to start_with("🎤 Твої оцінки «queen»: 1 пісня")
      expect(command("мої оцінки альбоми queen", user: me).text).to eq("🎤 У тебе нема оцінених альбомів артиста «queen».")
    end

    it "limits the artist list to albums or songs" do
      create(:review, chat: chat, release: share.release, score: 8)

      expect(command("оцінки пісні queen").text).to start_with("🎤 Оцінки «queen»: 1 пісня")
      expect(command("оцінки альбоми queen").text).to eq("🎤 Не знайшов оцінених альбомів артиста «queen».")
      expect(command("оцінки альбоми").text).to eq("🎤 Не знайшов оцінених релізів артиста «альбоми».")
    end

    it "answers a list longer than one message as a batch of HTML messages" do
      31.times { create(:review, chat: chat, release: create(:release, :resolved), score: 7) }

      reply = command("оцінки queen")
      expect(reply).to be_a(Response::Batch)
      expect(reply.outcomes).to all(be_a(Response::Html))
      expect(reply.outcomes.size).to eq(2)
    end

    it "explains how to use it when it isn't a reply to a release" do
      expect(command("оцінки")).to start_with("Відповідай цією командою")
      expect(command("оцінки", reply_to_message: { message_id: 999 })).to start_with("Відповідай цією командою")
    end
  end

  describe "through a chat" do
    def dispatch(update)
      TelegramUpdates::Dispatcher.new(update.deep_stringify_keys).call
    end

    before do
      chat.update!(telegram_id: telegram_chat[:id].to_s, mode: :quiet)
      create(:release_share, chat: chat, release: create(:release, :resolved), telegram_message_id: 42)
    end

    it "sends each message of a long artist list on its own, as HTML" do
      31.times { create(:review, chat: chat, release: create(:release, :resolved), score: 7) }

      dispatch(message_update(text: "@test_bot оцінки Queen", message_id: 100))

      expect(fake_telegram.sent_messages.map { |sent| sent[:parse_mode] }).to eq(%w[HTML HTML])
      expect(fake_telegram.sent_messages.map { |sent| sent[:text] }).to match([ start_with("🎤 Оцінки «queen»: 31 реліз"), start_with("31. ") ])
      expect(chat.messages.where(role: :assistant).pluck(:telegram_message_id)).to all(be_present)
    end

    it "answers оцінки replied to a release instead of storing it as feedback" do
      dispatch(message_update(text: "@test_bot оцінки", message_id: 100, reply_to_message: { message_id: 42 }))

      expect(fake_telegram.sent_messages.sole[:text]).to start_with("🎵 Queen — Bohemian Rhapsody · пісня")
      expect(Review.count).to eq(0)
    end

    it "skips a release replied to with пропусти or an alias, without storing it as feedback" do
      %w[пропусти пропускаю скіпаю скіп пропуск SKIP].each_with_index do |word, index|
        ReleaseSkip.delete_all
        dispatch(message_update(update_id: index + 1, text: "@test_bot #{word}", message_id: 100 + index, reply_to_message: { message_id: 42 }))

        expect(fake_telegram.sent_messages.last[:text]).to start_with("⏭ Пропустив 🎵 Queen — Bohemian Rhapsody")
        expect(ReleaseSkip.count).to eq(1)
      end
      expect(Review.count).to eq(0)
    end

    it "answers топ in any mode" do
      chat.update!(mode: :accountant)

      dispatch(message_update(text: "@test_bot топ"))

      expect(fake_telegram.sent_messages.sole[:text]).to start_with("🏆 Топ за весь час:")
    end
  end

  describe "achievements" do
    let(:me) { create(:user, first_name: "Me", last_name: nil, chats: [ chat ]) }

    it "lists them for ачівки or досягнення, and the asker's for мої ачівки or мої досягнення" do
      overview = Achievements::Overview.new(chat: chat).text
      mine = Achievements::Personal.new(chat: chat, user: me).text

      %w[ачівки досягнення].each { |text| expect(described_class.new(command: text, chat: chat, user: me).call).to eq(overview) }
      [ "мої ачівки", "мої досягнення" ].each { |text| expect(described_class.new(command: text, chat: chat, user: me).call).to eq(mine) }
    end
  end
end
