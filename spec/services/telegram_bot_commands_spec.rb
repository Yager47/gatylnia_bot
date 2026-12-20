require "rails_helper"

RSpec.describe TelegramBotCommands do
  it "lists /menu in the Menu button of group chats" do
    described_class.new.register

    expect(fake_telegram.calls).to eq([
      [ :set_my_commands, { commands: [ { command: "menu", description: "Меню Камертону" } ], scope: { type: "all_group_chats" } } ]
    ])
  end
end
