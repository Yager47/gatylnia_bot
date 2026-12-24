require "rails_helper"

RSpec.describe QuietHandler do
  # Through the dispatcher, so the chat and user get created like in production.
  def dispatch(update)
    TelegramUpdates::Dispatcher.new(update.deep_stringify_keys).call
  end

  let!(:chat) { create(:chat, telegram_id: telegram_chat[:id].to_s, mode: :quiet) }

  def sent_texts
    fake_telegram.sent_messages.map { |params| params[:text] }
  end

  it "records a message without replying, even to an exact-match phrase" do
    dispatch(message_update(text: "Ало"))

    expect(sent_texts).to be_empty
    expect(Message.sole).to have_attributes(role: "user", content: "Ало", user: User.sole)
    expect(chat.users).to contain_exactly(User.sole)
  end

  it "doesn't call the AI when the bot is mentioned" do
    dispatch(message_update(text: "@test_bot як справи"))

    expect(sent_texts).to be_empty
  end

  it "answers bot commands" do
    dispatch(message_update(text: "@test_bot камертон: увімкни"))

    expect(sent_texts).to eq([ "Камертон увімкнено." ])
    expect(chat.reload.camerton_enabled).to be(true)
  end

  it "sends an HTML command reply with the HTML parse mode" do
    chat.update!(camerton_enabled: true)
    create(:release_share, chat: chat, release: create(:release, :resolved), telegram_message_id: 7)

    dispatch(message_update(text: "@test_bot що послухати"))

    sent = fake_telegram.sent_messages.sole
    expect(sent).to include(parse_mode: "HTML", text: include(%(<a href="https://t.me/c/1234567890/7">)))
    expect(sent[:link_preview_options].to_h).to eq(is_disabled: true)
  end

  it "removes the sender's review of a release on request, in their own words" do
    chat.update!(camerton_enabled: true)
    allow_any_instance_of(Removals::RequestClassifier).to receive(:call).and_return("review")
    share = create(:release_share, chat: chat, release: create(:release, :resolved), telegram_message_id: 7)
    dispatch(message_update(text: "Топ", message_id: 8, reply_to_message: { message_id: 7, text: "link" }))
    expect(Review.count).to eq(1)

    dispatch(message_update(update_id: 2, text: "@test_bot прибери моє ревю", message_id: 9, reply_to_message: { message_id: 7, text: "link" }))

    expect(Review.count).to eq(0)
    expect(sent_texts.last).to eq("Видалив твою оцінку: #{Camerton::Formatting.release(share.release)}")
  end

  it "can switch back to another mode" do
    dispatch(message_update(text: "@test_bot режим: звичайний"))

    expect(sent_texts).to eq([ "Активовано звичайний режим." ])
    expect(chat.reload).to be_default
  end

  it "only records a video note: no reply, no transcription" do
    dispatch(message_update(text: nil, message_id: 88, video_note: { file_id: "file-1", duration: 10, length: 400 }))

    expect(Message.sole).to have_attributes(telegram_message_id: 88, content: "Петро Тест записав відео 10s.")
    expect(HandleVideoNoteJob).not_to have_been_enqueued
    expect(sent_texts).to be_empty
  end

  it "ignores edits" do
    dispatch(edited_message_update(text: "@test_bot камертон: увімкни"))

    expect(sent_texts).to be_empty
    expect(chat.reload.camerton_enabled).to be(false)
  end
end
