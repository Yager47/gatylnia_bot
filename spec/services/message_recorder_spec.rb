require "rails_helper"

RSpec.describe MessageRecorder do
  let(:chat) { create(:chat) }

  it "notes whose message a reply is to when that one wasn't recorded (a photo)" do
    photo = { message_id: 7, from: { id: 555, first_name: "Петро", last_name: "П" }, photo: [ {} ] }
    message = { message_id: 8, text: "ахахах", reply_to_message: photo }.with_indifferent_access

    record = described_class.new(chat: chat, telegram_message: message, user: create(:user)).record

    expect(record.reload.reply_snapshot).to eq("telegram_message_id" => 7, "user_telegram_id" => "555", "user_name" => "Петро П", "media" => "photo")
  end
end
