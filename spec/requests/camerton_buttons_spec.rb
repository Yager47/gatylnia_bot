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

  describe "menu" do
    it "posts the menu for /menu, opens a list's sub-menu, and runs the pick for the presser as a new message" do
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
      expect(submenu[:reply_markup].inline_keyboard[2].first.switch_inline_query_current_chat).to eq("що послухати ")

      press("menu:to_listen:all", update_id: 12, message_id: menu_id, from: olya)

      answer = fake_telegram.sent_messages.last
      expect(fake_telegram.sent_messages.size).to eq(2)
      expect(answer[:text]).to start_with("🎧 Що ще послухати — Оля:")
      expect(answer[:reply_markup].inline_keyboard.first.map(&:callback_data)).to eq([ "pl:#{PagedList.sole.id}:1" ])
      expect(PagedList.sole.requested_by.telegram_id).to eq("777")
      expect(chat.users.find_by(telegram_id: "777")).to be_present
      expect(fake_telegram.edited_messages.last).to include(message_id: menu_id, text: "🎚 Камертон — що показати?")
      expect(chat.messages.find_by!(telegram_message_id: menu_id).content).to eq("🎚 Камертон — що показати?")
    end

    it "runs a plain button without touching the menu" do
      press("menu:stats", update_id: 14, message_id: 5)

      expect(fake_telegram.sent_messages.sole[:text]).to start_with("📊 Статистика Камертона:")
      expect(fake_telegram.edited_messages).to be_empty
    end

    it "answers Рятуй with the help as a new message" do
      press("menu:help", update_id: 13, message_id: 5)

      expect(fake_telegram.sent_messages.sole).to include(parse_mode: "HTML")
      expect(fake_telegram.sent_messages.sole[:text]).to include("Камертон 🎵:")
    end

    it "ignores menu presses in a chat with Camerton off" do
      chat.update!(camerton_enabled: false)

      press("menu:top", update_id: 12, message_id: 5)

      expect(fake_telegram.sent_messages).to be_empty
      expect(TelegramUpdate.sole.status).to eq("ignored")
    end
  end
end
