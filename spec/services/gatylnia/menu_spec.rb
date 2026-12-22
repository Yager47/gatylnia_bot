require "rails_helper"

RSpec.describe Gatylnia::Menu do
  let(:chat) { create(:chat) }
  let(:user) { create(:user, chats: [ chat ]) }

  def data(screen)
    described_class.screen(screen, chat: chat).markup.inline_keyboard.flatten.map(&:callback_data)
  end

  # Every button reachable from the main menu.
  def all_buttons
    seen = []
    queue = [ "main" ]
    until queue.empty?
      data(queue.shift).each do |button|
        next if seen.include?(button)

        seen << button
        screen = described_class.press(button, chat: chat)&.screen
        queue << screen if screen
      end
    end
    seen
  end

  it "has something to do for every button, and a command the bot answers" do
    buttons = all_buttons
    # Main, weapons, stats, their periods, removals, « Назад to main.
    expect(buttons.size).to eq(11 + 3 + 3 + 9 + 2 + 1)

    buttons.each do |button|
      press = described_class.press(button, chat: chat)
      expect(press).to be_present, button
      next unless press.command

      expect(Response.answer?(Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{press.command}").call)).to be(true), button
    end
  end

  it "only has the жмихкоїни in accountant mode, and nothing in quiet mode" do
    chat.update!(mode: :accountant)
    expect(all_buttons_allowed(%w[gm:balance gm:limit gm:coins gm:start gm:rps gm:remove gm:rps:rock gm:gato:day])).to eq(%w[gm:balance gm:limit gm:coins gm:start])
    chat.update!(mode: :quiet)
    expect(all_buttons_allowed(%w[gm:balance gm:start])).to be_empty
  end

  it "ignores unknown data" do
    expect(all_buttons_allowed(%w[gm:nope gm:rps:gun gm:gato:year gm:remove:pushups menu:main])).to be_empty
  end

  def all_buttons_allowed(buttons)
    buttons.select { |button| described_class.press(button, chat: chat) }
  end
end
