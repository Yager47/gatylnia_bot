require "rails_helper"

RSpec.describe Camerton::Menu do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:user) { create(:user, chats: [ chat ]) }

  def buttons(html)
    html.markup.inline_keyboard.map { |row| row.map { |button| [ button.text, button.callback_data || "inline: #{button.switch_inline_query_current_chat}" ] } }
  end

  def answers?(command)
    Response.answer?(Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{command}").call)
  end

  it "is the menu text with a button per command, two to a row" do
    message = described_class.message
    rows = buttons(message)

    expect(message).to be_a(Response::Html)
    expect(message.text).to eq("🎚 Камертон — що показати?")
    expect(rows.map(&:size)).to eq([ 2, 2, 2, 2, 2, 2, 2, 1 ])
    expect(rows.first).to eq([ [ "🎧 Шо послухати", "menu:to_listen" ], [ "🔁 Шо переслухати", "menu:relisten" ] ])
    expect(rows[-2].map(&:first)).to eq([ "🏅 Ачівки", "🎯 Вгадай альбом" ])
    expect(rows.last.map(&:first)).to eq([ "🆘 Рятуй" ])
  end

  it "has a sub-menu for each list: everything, songs, albums, a prefilled search, back" do
    expect(described_class.screen("to_listen").text).to eq("🎧 Шо послухати — які саме?")
    expect(buttons(described_class.screen("to_listen"))).to eq([
      [ [ "Усе", "menu:to_listen:all" ] ],
      [ [ "🎵 Пісні", "menu:to_listen:song" ], [ "💿 Альбоми", "menu:to_listen:album" ] ],
      [ [ "🔎 Жанри / Артисти", "inline: що послухати " ] ],
      [ [ "« Назад", "menu:main" ] ]
    ])
    expect(buttons(described_class.screen("relisten"))[2]).to eq([ [ "🔎 Жанри / Артисти", "inline: що переслухати " ] ])
  end

  it "fits every button's callback data in Telegram's 64 bytes" do
    screens = [ described_class::MAIN, *described_class::SUBMENUS ].map { |name| described_class.screen(name) }
    data = screens.flat_map { |html| html.markup.inline_keyboard.flatten.filter_map(&:callback_data) }

    expect(data.map(&:bytesize).max).to be <= 64
  end

  it "runs a plain button's command, leaving the menu as it is" do
    expect(described_class.press("menu:top")).to eq(described_class::Press.new(command: "топ", screen: nil))
  end

  it "opens a sub-menu for the lists and goes back to the main menu" do
    expect(described_class.press("menu:to_listen")).to eq(described_class::Press.new(command: nil, screen: "to_listen"))
    expect(described_class.press("menu:relisten")).to eq(described_class::Press.new(command: nil, screen: "relisten"))
    expect(described_class.press("menu:main")).to eq(described_class::Press.new(command: nil, screen: "main"))
  end

  it "runs a sub-menu's filtered list and turns the menu back to the main screen" do
    expect(described_class.press("menu:to_listen:all")).to eq(described_class::Press.new(command: "що послухати", screen: "main"))
    expect(described_class.press("menu:to_listen:song").command).to eq("що послухати пісні")
    expect(described_class.press("menu:relisten:album")).to eq(described_class::Press.new(command: "що переслухати альбоми", screen: "main"))
  end

  it "maps every press to a command the bot answers" do
    commands = (described_class::BUTTONS.keys - described_class::SUBMENUS).map { |key| described_class.press("menu:#{key}").command } +
      described_class::SUBMENUS.product(described_class::FILTERS.keys).map { |key, filter| described_class.press("menu:#{key}:#{filter}").command }

    commands.each { |command| expect(answers?(command)).to be(true), command }
  end

  it "answers the prefilled search once a genre or artist is typed after it" do
    expect(answers?("що послухати jazz")).to be(true)
    expect(answers?("що переслухати coltrane")).to be(true)
  end

  it "has Рятуй answer with the help" do
    help = Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{described_class.press('menu:help').command}").call

    expect(help).to eq(Response::Html.new(text: Response::Help.new(chat: chat).text))
  end

  it "knows nothing of other callback data" do
    [ "menu:nope", "menu:top:song", "menu:to_listen:nope", "menu:main:all", "pl:1:2", nil ].each do |data|
      expect(described_class.press(data)).to be_nil, data.inspect
    end
  end
end
