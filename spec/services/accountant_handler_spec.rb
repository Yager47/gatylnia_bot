require "rails_helper"

RSpec.describe AccountantHandler do
  let!(:chat) { create(:chat, telegram_id: telegram_chat[:id].to_s, mode: :accountant) }

  it "only records a video note: no reply, no transcription" do
    update = message_update(text: nil, message_id: 88, video_note: { file_id: "file-1", duration: 10, length: 400 })
    TelegramUpdates::Dispatcher.new(update.deep_stringify_keys).call

    expect(Message.sole).to have_attributes(telegram_message_id: 88, content: "Петро Тест записав відео 10s.", user: User.sole)
    expect(HandleVideoNoteJob).not_to have_been_enqueued
    expect(fake_telegram.sent_messages).to be_empty
  end
end
