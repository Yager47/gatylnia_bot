require "rails_helper"

RSpec.describe BotMenu do
  def data(html)
    html.markup.inline_keyboard.flatten.map(&:callback_data)
  end

  def start(mode, camerton:)
    described_class.start(build(:chat, mode: mode, camerton_enabled: camerton))
  end

  it "opens the гатильня menu in default mode, with no way back to a choice" do
    menu = start(:default, camerton: false)

    expect(menu.text).to eq("🚽 Гатильня — що робимо?")
    expect(data(menu)).to eq(%w[gm:rps gm:balance gm:limit gm:stats gm:remove gm:fu gm:support gm:roast gm:anecdote gm:rhythm gm:help])
  end

  it "asks which one when both apply, and each leads back" do
    chat = build(:chat, mode: :default, camerton_enabled: true)

    expect(data(described_class.start(chat))).to eq(%w[gm:main menu:main])
    expect(data(Gatylnia::Menu.screen("main", chat: chat)).last).to eq("gm:start")
    expect(data(Camerton::Menu.screen(chat: chat)).last).to eq("gm:start")
  end

  it "opens Camerton's in accountant mode, with the жмихкоїни at the end" do
    menu = start(:accountant, camerton: true)

    expect(menu.text).to eq(Camerton::Menu::TEXT)
    expect(data(menu).last).to eq("gm:coins")
    expect(data(start(:accountant, camerton: false))).to eq(%w[gm:balance gm:limit])
  end

  it "opens Camerton's alone in quiet mode, and nothing without it" do
    expect(start(:quiet, camerton: true)).to eq(Camerton::Menu.message)
    expect(start(:quiet, camerton: false)).to be_nil
  end
end
