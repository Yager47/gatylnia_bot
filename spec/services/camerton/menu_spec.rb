require "rails_helper"

RSpec.describe Camerton::Menu do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:user) { create(:user, chats: [ chat ]) }

  it "is the menu text with a button per command, two to a row" do
    message = described_class.message
    rows = message.markup.inline_keyboard

    expect(message).to be_a(Response::Html)
    expect(message.text).to eq("🎚 Камертон — що показати?")
    expect(rows.map(&:size)).to eq([ 2, 2, 2, 2, 2, 2, 2 ])
    expect(rows.last.map(&:text)).to eq([ "🏅 Ачівки", "🆘 Рятуй" ])
    expect(rows.first.map { |button| [ button.text, button.callback_data ] })
      .to eq([ [ "🎧 Шо послухати", "menu:to_listen" ], [ "🔁 Шо переслухати", "menu:relisten" ] ])
  end

  it "fits every button's callback data in Telegram's 64 bytes" do
    expect(described_class.message.markup.inline_keyboard.flatten.map { |button| button.callback_data.bytesize }.max).to be <= 64
  end

  it "maps each button to a command the bot answers" do
    described_class::BUTTONS.each_key do |key|
      command = described_class.command("menu:#{key}")
      outcome = Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{command}").call

      expect(Response.answer?(outcome)).to be(true), "menu:#{key} (#{command})"
    end
  end

  it "has Рятуй answer with the help" do
    help = Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{described_class.command('menu:help')}").call

    expect(help).to eq(Response::Html.new(text: Response::Help.new(chat: chat).text))
  end

  it "knows no command for other callback data" do
    expect(described_class.command("menu:nope")).to be_nil
    expect(described_class.command("pl:1:2")).to be_nil
    expect(described_class.command(nil)).to be_nil
  end
end
