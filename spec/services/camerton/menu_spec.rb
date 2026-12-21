require "rails_helper"

RSpec.describe Camerton::Menu do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:user) { create(:user, chats: [ chat ]) }

  def buttons(html)
    html.markup.inline_keyboard.map { |row| row.map { |button| [ button.text, button.callback_data ] } }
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

  it "has a sub-menu for each list: everything, songs, albums, genres, back" do
    expect(described_class.screen("to_listen").text).to eq("🎧 Шо послухати — які саме?")
    expect(buttons(described_class.screen("to_listen"))).to eq([
      [ [ "Усе", "menu:to_listen:all" ] ],
      [ [ "🎵 Пісні", "menu:to_listen:song" ], [ "💿 Альбоми", "menu:to_listen:album" ] ],
      [ [ "🎸 Жанри", "menu:to_listen:genres" ] ],
      [ [ "« Назад", "menu:main" ] ]
    ])
    expect(buttons(described_class.screen("relisten"))[2]).to eq([ [ "🎸 Жанри", "menu:relisten:genres" ] ])
  end

  describe "genres" do
    def share(genres)
      create(:release_share, chat: chat, release: create(:release, :resolved, genres: genres))
    end

    def hash(genre)
      Digest::SHA1.hexdigest(genre)[0, 8]
    end

    it "shows the chat's genres, the most releases first, two to a row, and back to the sub-menu" do
      share([ "Rock" ])
      share([ "Rock", "Folk, World, & Country" ])
      share([ "Jazz" ])
      create(:release_share, release: create(:release, :resolved, genres: [ "Classical" ]))

      screen = described_class.screen("to_listen:genres", chat: chat)

      expect(screen.text).to eq("🎧 Шо послухати — який жанр?")
      expect(buttons(screen)).to eq([
        [ [ "Rock", "menu:to_listen:g#{hash('Rock')}" ], [ "Folk, World, & Country", "menu:to_listen:g#{hash('Folk, World, & Country')}" ] ],
        [ [ "Jazz", "menu:to_listen:g#{hash('Jazz')}" ] ],
        [ [ "« Назад", "menu:to_listen" ] ]
      ])
    end

    it "says so when no release has a genre yet" do
      screen = described_class.screen("relisten:genres", chat: chat)

      expect(screen.text).to eq("🔁 Шо переслухати: ще нема релізів із жанром з Discogs.")
      expect(buttons(screen)).to eq([ [ [ "« Назад", "menu:relisten" ] ] ])
    end

    it "opens the genres screen and runs the list for the genre pressed, which the bot answers" do
      share([ "Folk, World, & Country" ])

      expect(described_class.press("menu:to_listen:genres")).to eq(described_class::Press.new(command: nil, screen: "to_listen:genres"))
      press = described_class.press("menu:relisten:g#{hash('Folk, World, & Country')}", chat: chat)
      expect(press).to eq(described_class::Press.new(command: "що переслухати folk, world, & country", screen: "main"))
      expect(answers?(press.command)).to be(true)
    end

    it "knows no genre the chat doesn't have, nor genres for Топ" do
      share([ "Rock" ])

      expect(described_class.press("menu:to_listen:g#{hash('Jazz')}", chat: chat)).to be_nil
      expect(described_class.press("menu:to_listen:g#{hash('Rock')}")).to be_nil
      expect(described_class.press("menu:top:genres")).to be_nil
      expect(described_class.press("menu:top:g#{hash('Rock')}", chat: chat)).to be_nil
    end

    it "fits the callback data in Telegram's 64 bytes" do
      share([ "Folk, World, & Country", "Brass & Military", "Stage & Screen" ])

      data = described_class.screen("to_listen:genres", chat: chat).markup.inline_keyboard.flatten.map(&:callback_data)

      expect(data.map(&:bytesize).max).to be <= 64
    end
  end

  it "has a sub-menu for Топ and Дно: everything, songs, albums, a period, back" do
    expect(described_class.screen("top").text).to eq("🏆 Топ — які саме?")
    expect(buttons(described_class.screen("top"))).to eq([
      [ [ "Усе", "menu:top:all" ] ],
      [ [ "🎵 Пісні", "menu:top:song" ], [ "💿 Альбоми", "menu:top:album" ] ],
      [ [ "За тиждень", "menu:top:week" ], [ "За місяць", "menu:top:month" ], [ "За рік", "menu:top:year" ] ],
      [ [ "« Назад", "menu:main" ] ]
    ])
    expect(buttons(described_class.screen("bottom")).flatten(1).map(&:last)).to include("menu:bottom:year")
  end

  it "fits every button's callback data in Telegram's 64 bytes" do
    screens = [ described_class::MAIN, *described_class::SUBMENUS ].map { |name| described_class.screen(name) }
    data = screens.flat_map { |html| html.markup.inline_keyboard.flatten.filter_map(&:callback_data) }

    expect(data.map(&:bytesize).max).to be <= 64
  end

  it "runs a plain button's command, leaving the menu as it is" do
    expect(described_class.press("menu:stats")).to eq(described_class::Press.new(command: "статистика", screen: nil))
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
    expect(described_class.press("menu:top:album")).to eq(described_class::Press.new(command: "топ альбоми", screen: "main"))
    expect(described_class.press("menu:bottom:month")).to eq(described_class::Press.new(command: "дно за місяць", screen: "main"))
    expect(described_class.press("menu:top")).to eq(described_class::Press.new(command: nil, screen: "top"))
  end

  it "maps every press to a command the bot answers" do
    commands = (described_class::BUTTONS.keys - described_class::SUBMENUS).map { |key| described_class.press("menu:#{key}").command } +
      described_class::FILTERS.flat_map { |key, filters| filters.keys.map { |filter| described_class.press("menu:#{key}:#{filter}").command } }

    commands.each { |command| expect(answers?(command)).to be(true), command }
  end

  it "answers a typed genre or artist, which has no button" do
    expect(answers?("що послухати jazz")).to be(true)
    expect(answers?("що переслухати coltrane")).to be(true)
  end

  it "has Рятуй answer with the help" do
    help = Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{described_class.press('menu:help').command}").call

    expect(help).to eq(Response::Html.new(text: Response::Help.new(chat: chat).text))
  end

  it "knows nothing of other callback data" do
    [ "menu:nope", "menu:stats:song", "menu:to_listen:week", "menu:top:nope", "menu:main:all", "pl:1:2", nil ].each do |data|
      expect(described_class.press(data)).to be_nil, data.inspect
    end
  end
end
