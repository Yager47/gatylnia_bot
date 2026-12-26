require "rails_helper"

RSpec.describe "Camerton buttons: menu and list pages", type: :request do
  let!(:chat) { create(:chat, telegram_id: "-1001234567890", mode: :quiet, camerton_enabled: true) }

  def post_update(payload)
    perform_enqueued_jobs do
      post "/telegram/webhook", params: payload, headers: { "X-Telegram-Bot-Api-Secret-Token" => ENV.fetch("TELEGRAM_WEBHOOK_SECRET") }, as: :json
    end
  end

  def press(data, update_id:, message_id:, chat_id: -1_001_234_567_890, chat_type: "supergroup", from: telegram_from)
    post_update({
      update_id: update_id,
      callback_query: {
        id: "cq#{update_id}", from: from, data: data, chat_instance: "1",
        message: { message_id: message_id, date: Time.current.to_i, chat: telegram_chat(id: chat_id, type: chat_type), text: "…" }
      }
    })
  end

  def deleted_ids
    fake_telegram.calls.filter_map { |name, params| params[:message_id] if name == :delete_message }
  end

  def keyboard(params)
    params[:reply_markup].inline_keyboard.first.map(&:callback_data)
  end

  before do
    sharer = create(:user, chats: [ chat ])
    12.times do |index|
      release = create(:release, :resolved, artist: "Artist", title: "R#{index}")
      create(:release_share, chat: chat, release: release, user: sharer, shared_at: index.days.ago)
    end
  end

  it "sends the first page with a Ще button and edits it to the page pressed" do
    post_update(message_update(update_id: 1, text: "@test_bot шо послухати"))

    sent = fake_telegram.sent_messages.sole
    paged_list = PagedList.sole
    expect(sent[:text]).to include("сторінка 1 з 2")
    expect(keyboard(sent)).to eq([ "pl:#{paged_list.id}:1" ])
    reply = chat.messages.assistant.sole

    press("pl:#{paged_list.id}:1", update_id: 2, message_id: reply.telegram_message_id)

    edit = fake_telegram.edited_messages.sole
    expect(edit).to include(chat_id: "-1001234567890", message_id: reply.telegram_message_id, parse_mode: "HTML")
    expect(edit[:text]).to include("🎵 Artist — R10").and include("сторінка 2 з 2")
    expect(keyboard(edit)).to eq([ "pl:#{paged_list.id}:0" ])
    expect(reply.reload.content).to eq(edit[:text])
    expect(fake_telegram.calls.map(&:first)).to include(:answer_callback_query)
    expect(TelegramUpdate.find_by!(update_id: 2)).to have_attributes(update_type: "callback_query", status: "processed")
  end

  it "lets only who asked turn the pages; anyone else's press is answered and changes nothing" do
    post_update(message_update(update_id: 1, text: "@test_bot шо послухати"))
    reply = chat.messages.assistant.sole
    create(:user, telegram_id: "777", chats: [ chat ])

    press("pl:#{PagedList.sole.id}:1", update_id: 2, message_id: reply.telegram_message_id, from: telegram_from(id: 777, username: "olya"))

    expect(fake_telegram.edited_messages).to be_empty
    expect(fake_telegram.calls.last).to eq([ :answer_callback_query, { callback_query_id: "cq2" } ])
    expect(TelegramUpdate.find_by!(update_id: 2).status).to eq("ignored")
  end

  it "answers a press it can't use, so the button stops spinning, and changes nothing" do
    press("pl:999:1", update_id: 3, message_id: 5)

    expect(fake_telegram.calls).to eq([ [ :answer_callback_query, { callback_query_id: "cq3" } ] ])
    expect(TelegramUpdate.sole.status).to eq("ignored")
  end

  it "ignores presses outside group chats and in chats with Camerton off" do
    paged_list = create(:paged_list, chat: chat)

    press("pl:#{paged_list.id}:1", update_id: 4, message_id: 5, chat_id: 777, chat_type: "private")
    chat.update!(camerton_enabled: false)
    press("pl:#{paged_list.id}:1", update_id: 5, message_id: 5)

    expect(fake_telegram.edited_messages).to be_empty
    expect(TelegramUpdate.pluck(:status)).to eq(%w[ignored ignored])
  end

  describe "вгадай реліз" do
    let(:masker) { double("Camerton::ReviewMasker") }

    before do
      petro = create(:user, first_name: "Петро", last_name: nil, chats: [ chat ])
      albums = Array.new(6) { |index| create(:release, :resolved, :album, artist: "Band #{index}", title: "LP #{index}") }
      albums.each { |album| create(:release_share, chat: chat, release: album, user: petro) }
      albums.first(2).each do |album|
        review = create(:review, chat: chat, release: album, user: petro, score: 8)
        create(:review_message, review: review, text: "#{album.artist} гітари як скло, вокал десь з іншої кімнати")
      end
      allow(Camerton::ReviewMasker).to receive(:new).and_return(masker)
      allow(masker).to receive(:call) { |release:, messages:| messages.sole.text.sub(release.artist, "▒▒▒") }
    end

    def answer_data(game)
      "gg:#{game.id}:#{game.option_release_ids.index(game.release_id)}"
    end

    it "starts from the menu, takes only the player's answer, and Ще раз posts the next round" do
      press("menu:guess", update_id: 20, message_id: 5)

      question = fake_telegram.sent_messages.sole
      game = GuessGame.sole
      expect(question).to include(parse_mode: "HTML")
      expect(question[:text]).to include("<blockquote>▒▒▒ гітари як скло")
      expect(question[:reply_markup].inline_keyboard.flatten.map(&:callback_data)).to eq((0..5).map { |index| "gg:#{game.id}:#{index}" })
      message_id = chat.messages.assistant.sole.telegram_message_id
      olya = telegram_from(id: 777, first_name: "Оля", last_name: nil, username: "olya")
      create(:user, telegram_id: "777", chats: [ chat ])

      press(answer_data(game), update_id: 21, message_id: message_id, from: olya)

      expect(fake_telegram.edited_messages).to be_empty
      expect(TelegramUpdate.find_by!(update_id: 21).status).to eq("ignored")

      press(answer_data(game), update_id: 22, message_id: message_id)

      edit = fake_telegram.edited_messages.sole
      expect(edit).to include(message_id: message_id, parse_mode: "HTML")
      expect(edit[:text]).to include("✅ Вгадав!", "Відгук: Петро, 8/10", "Рахунок: 1 з 1")
      expect(chat.messages.find_by!(telegram_message_id: message_id).content).to eq(edit[:text])

      press("gg:#{game.id}:n", update_id: 23, message_id: message_id)

      expect(fake_telegram.sent_messages.size).to eq(2)
      expect(fake_telegram.sent_messages.last[:text]).to include("🎯 <b>Вгадай альбом</b>")
      expect(GuessGame.count).to eq(2)
    end

    it "starts from the command too, by any of its names" do
      [ "вгадай реліз", "вгадай" ].each_with_index do |command, index|
        post_update(message_update(update_id: 30 + index, text: "@test_bot #{command}"))
      end

      expect(fake_telegram.sent_messages.map { |message| message[:text] }).to all(include("Який це альбом?"))
      expect(GuessGame.count).to eq(2)
    end

    it "still starts from the old name" do
      post_update(message_update(update_id: 30, text: "@test_bot вгадай альбом"))

      expect(fake_telegram.sent_messages.sole[:text]).to include("Який це альбом?")
    end
  end

  describe "menu" do
    it "posts the menu for /menu, opens a list's sub-menu, runs the pick for the presser as a new message and deletes the menu" do
      post_update(command_update("/menu", update_id: 10))
      menu = fake_telegram.sent_messages.sole
      menu_id = chat.messages.assistant.sole.telegram_message_id
      expect(menu[:text]).to eq("🎚 Камертон — що показати?")
      expect(menu[:reply_markup].inline_keyboard.first.map(&:callback_data)).to eq(%w[menu:to_listen menu:relisten])
      olya = telegram_from(id: 777, first_name: "Оля", last_name: nil, username: "olya")

      press("menu:to_listen", update_id: 11, message_id: menu_id, from: olya)

      submenu = fake_telegram.edited_messages.last
      expect(fake_telegram.sent_messages.size).to eq(1)
      expect(submenu).to include(message_id: menu_id, text: "🎧 Шо послухати — які саме?")
      expect(submenu[:reply_markup].inline_keyboard[2].first.callback_data).to eq("menu:to_listen:genres")

      expect(deleted_ids).to be_empty

      press("menu:to_listen:all", update_id: 12, message_id: menu_id, from: olya)

      answer = fake_telegram.sent_messages.last
      expect(fake_telegram.sent_messages.size).to eq(2)
      expect(answer[:text]).to start_with("🎧 Що ще послухати — Оля:")
      expect(answer[:reply_markup].inline_keyboard.first.map(&:callback_data)).to eq([ "pl:#{PagedList.sole.id}:1" ])
      expect(PagedList.sole.requested_by.telegram_id).to eq("777")
      expect(chat.users.find_by(telegram_id: "777")).to be_present
      expect(fake_telegram.edited_messages.size).to eq(1)
      expect(fake_telegram.calls.last).to eq([ :delete_message, { chat_id: "-1001234567890", message_id: menu_id } ])
      expect(chat.messages.find_by(telegram_message_id: menu_id)).to be_nil
    end

    it "opens the genres screen and runs the list for the genre pressed" do
      chat.release_shares.first.release.update!(genres: [ "Jazz" ])

      press("menu:to_listen:genres", update_id: 17, message_id: 5)

      genres = fake_telegram.edited_messages.sole
      expect(genres).to include(message_id: 5, text: "🎧 Шо послухати — який жанр?")
      expect(genres[:reply_markup].inline_keyboard.first.map(&:text)).to eq([ "Jazz" ])

      press(genres[:reply_markup].inline_keyboard.first.first.callback_data, update_id: 18, message_id: 5)

      expect(fake_telegram.sent_messages.sole[:text]).to include("Artist — R").and include("jazz")
      expect(deleted_ids).to eq([ 5 ])
    end

    it "opens Топ's sub-menu and runs the filtered ranking" do
      press("menu:top", update_id: 15, message_id: 5)

      expect(fake_telegram.edited_messages.sole).to include(message_id: 5, text: "🏆 Топ — які саме?")

      press("menu:top:week", update_id: 16, message_id: 5)

      expect(fake_telegram.sent_messages.sole[:text]).to include("поточний тиждень")
      expect(deleted_ids).to eq([ 5 ])
    end

    it "runs a plain button and deletes the menu" do
      press("menu:stats", update_id: 14, message_id: 5)

      expect(fake_telegram.sent_messages.sole[:text]).to start_with("📊 Статистика Камертона:")
      expect(fake_telegram.edited_messages).to be_empty
      expect(deleted_ids).to eq([ 5 ])
    end

    it "still answers, once, and keeps the menu when Telegram won't delete it" do
      menu = create(:message, chat: chat, role: :assistant, telegram_message_id: 5)
      allow(fake_telegram).to receive(:delete_message).and_raise(Faraday::TimeoutError)

      press("menu:stats", update_id: 14, message_id: 5)

      expect(fake_telegram.sent_messages.size).to eq(1)
      expect(TelegramUpdate.sole.status).to eq("processed")
      expect(Message.exists?(menu.id)).to be(true)
    end

    it "answers Рятуй with the help as a new message" do
      press("menu:help", update_id: 13, message_id: 5)

      expect(fake_telegram.sent_messages.sole).to include(parse_mode: "HTML")
      expect(fake_telegram.sent_messages.sole[:text]).to include("Камертон 🎵:")
    end

    describe "release menu" do
      let(:release) { create(:release, :resolved, artist: "Queen", title: "Bohemian Rhapsody") }
      let!(:share) { create(:release_share, chat: chat, release: release, telegram_message_id: 300) }
      let(:olya) { telegram_from(id: 777, first_name: "Оля", last_name: nil, username: "olya") }

      it "posts the release menu for /menu in reply to a release, and runs a press on it for the presser" do
        post_update(command_update("/menu", update_id: 40, reply_to_message: telegram_message(text: release.url, message_id: 300)))

        menu = fake_telegram.sent_messages.sole
        expect(menu[:text]).to end_with("🎵 Queen — Bohemian Rhapsody</a> — що показати?")
        expect(menu[:reply_markup].inline_keyboard.first.map(&:callback_data)).to eq([ "rel:#{share.id}:card", "rel:#{share.id}:skip" ])
        menu_id = chat.messages.assistant.sole.telegram_message_id

        press("rel:#{share.id}:card", update_id: 41, message_id: menu_id)

        expect(fake_telegram.sent_messages.last[:text]).to start_with("🎵 Queen — Bohemian Rhapsody · пісня\nОцінок ще нема.")

        press("rel:#{share.id}:skip", update_id: 42, message_id: menu_id, from: olya)

        expect(fake_telegram.sent_messages.last[:text]).to start_with("⏭ Пропустив 🎵 Queen — Bohemian Rhapsody.")
        expect(ReleaseSkip.sole.user.telegram_id).to eq("777")
        expect(fake_telegram.sent_messages.size).to eq(3)
        expect(fake_telegram.edited_messages).to be_empty
        expect(deleted_ids).to be_empty
      end

      it "opens the artist's screen on the menu, runs a pick as a new message and turns the menu back" do
        create(:review, chat: chat, release: release, user: create(:user, chats: [ chat ]), score: 8)

        press("rel:#{share.id}:artist", update_id: 44, message_id: 5)

        screen = fake_telegram.edited_messages.sole
        expect(fake_telegram.sent_messages).to be_empty
        expect(screen).to include(message_id: 5, parse_mode: "HTML")
        expect(screen[:text]).to end_with("🎤 Queen — чиї оцінки?")

        press("rel:#{share.id}:a_song", update_id: 45, message_id: 5)

        expect(fake_telegram.sent_messages.sole[:text]).to start_with("🎤 Оцінки «Queen»: 1 пісня, середня 8")
        expect(fake_telegram.edited_messages.last[:text]).to end_with("— що показати?")
      end

      it "ignores a press on another chat's share" do
        other = create(:release_share, chat: create(:chat, camerton_enabled: true), release: release)

        press("rel:#{other.id}:skip", update_id: 43, message_id: 5)

        expect(fake_telegram.sent_messages).to be_empty
        expect(ReleaseSkip.count).to eq(0)
        expect(TelegramUpdate.sole.status).to eq("ignored")
      end
    end

    it "ignores menu presses in a chat with Camerton off" do
      chat.update!(camerton_enabled: false)

      press("menu:top", update_id: 12, message_id: 5)

      expect(fake_telegram.sent_messages).to be_empty
      expect(TelegramUpdate.sole.status).to eq("ignored")
    end
  end
end
