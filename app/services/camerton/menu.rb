require "digest"
require "telegram/bot"

module Camerton
  # The Camerton menu: "/menu" or a bare "@bot" in a chat with Camerton on
  # (see BotMenu for one in default mode) posts a message with a button for each command that takes no arguments.
  # A press (CallbackQueryHandler) runs that command through
  # Response::BotCommand for whoever pressed, as if they had typed "@bot
  # <command>", posts the answer as a new message and deletes the menu.
  # Anyone may press.
  #
  # "Шо послухати" and "Шо переслухати" instead turn the menu message into
  # their sub-menu: Усе, Пісні, Альбоми, which run the list; 🎸 Жанри, a
  # screen with the chat's Discogs genres (Genres),
  # the most releases first, each running the list for that genre; and
  # « Назад. Styles and artists are typed ("шо послухати coltrane"). "Топ"
  # and "Дно" open one too: Усе,
  # Пісні, Альбоми, За тиждень, За місяць (one filter per press; a mix
  # like "топ альбоми за місяць" is still typed). It's one message, so
  # everyone sees the screen whoever pressed last left it on.
  module Menu
    # What a press does: run `command` (after "@bot") and close the menu, or
    # show `screen` on the menu message. One of the two is nil.
    Press = Data.define(:command, :screen)

    MAIN = "main".freeze
    TEXT = "🎚 Камертон — що показати?".freeze
    CALLBACK_DATA = /\Amenu:(\w+)(?::(\w+))?\z/

    # Callback key => [button label, command after "@bot"], in rows of two.
    BUTTONS = {
      "to_listen" => [ "🎧 Шо послухати", "що послухати" ],
      "relisten" => [ "🔁 Шо переслухати", "що переслухати" ],
      "taste" => [ "👅 Мій смак", "мій смак" ],
      "my_achievements" => [ "🏅 Мої ачівки", "мої ачівки" ],
      "top" => [ "🏆 Топ", "топ" ],
      "bottom" => [ "🗑 Дно", "дно" ],
      "stats" => [ "📊 Статистика", "статистика" ],
      "artists" => [ "🎤 Артисти", "артисти" ],
      "critics" => [ "🧐 Критики", "критики" ],
      "sharers" => [ "🎛 Камертони", "камертони" ],
      "controversial" => [ "⚖️ Суперечливі", "суперечливі" ],
      "genres" => [ "🎸 Жанри", "жанри" ],
      "achievements" => [ "🏅 Ачівки", "ачівки" ],
      "guess" => [ "🎯 Вгадай реліз", "вгадай реліз" ],
      "help" => [ "🆘 Рятуй", "рятуй" ]
    }.freeze

    # Sub-menu filter key => [button label, words after the command].
    KIND_FILTERS = {
      "all" => [ "Усе", nil ],
      "song" => [ "🎵 Пісні", "пісні" ],
      "album" => [ "💿 Альбоми", "альбоми" ]
    }.freeze
    PERIOD_FILTERS = {
      "week" => [ "За тиждень", "за тиждень" ],
      "month" => [ "За місяць", "за місяць" ]
    }.freeze

    # The main-menu keys that open a sub-menu instead of running at once,
    # with that sub-menu's filters.
    FILTERS = {
      "to_listen" => KIND_FILTERS,
      "relisten" => KIND_FILTERS,
      "top" => KIND_FILTERS.merge(PERIOD_FILTERS),
      "bottom" => KIND_FILTERS.merge(PERIOD_FILTERS)
    }.freeze
    SUBMENUS = FILTERS.keys.freeze
    # The sub-menus with a 🎸 Жанри screen, and its name's suffix.
    WITH_GENRES = %w[to_listen relisten].freeze
    GENRES = ":genres".freeze
    # A genre button's filter: "g" and the first hex digits of the genre's
    # SHA-1, as a genre can be longer than the callback data's 64 bytes
    # allow, and looked up among the chat's genres when pressed, so a new
    # genre can't shift which one a button means.
    GENRE_FILTER = /\Ag(\h{8})\z/

    module_function

    # The main menu, a sub-menu (SUBMENUS), or a sub-menu's genres
    # ("to_listen:genres", which needs the chat), as a Response::Html.
    def screen(name = MAIN, chat: nil)
      return main(chat) if name == MAIN
      return genres_screen(name.delete_suffix(GENRES), chat) if name.end_with?(GENRES)

      label = BUTTONS.fetch(name).first
      filters = FILTERS.fetch(name)
      rows = [
        [ filter_button(name, "all") ],
        KIND_FILTERS.keys.excluding("all").map { |key| filter_button(name, key) },
        PERIOD_FILTERS.keys.select { |key| filters.key?(key) }.map { |key| filter_button(name, key) },
        ([ button("🎸 Жанри", "#{name}:genres") ] if WITH_GENRES.include?(name)),
        [ button("« Назад", MAIN) ]
      ].compact.reject(&:empty?)
      html("#{label} — які саме?", rows)
    end

    def message(chat: nil)
      screen(MAIN, chat: chat)
    end

    # What a pressed button's callback data asks for, or nil when it isn't
    # a menu button (or a genre the chat no longer has).
    def press(data, chat: nil)
      match = CALLBACK_DATA.match(data.to_s)
      return unless match

      key, filter = match.captures
      if key == MAIN && filter.nil?
        Press.new(command: nil, screen: MAIN)
      elsif SUBMENUS.include?(key) && filter.nil?
        Press.new(command: nil, screen: key)
      elsif WITH_GENRES.include?(key) && filter == "genres"
        Press.new(command: nil, screen: "#{key}#{GENRES}")
      elsif WITH_GENRES.include?(key) && (genre_match = GENRE_FILTER.match(filter))
        genre = chat && genre_names(chat).find { |name| genre_hash(name) == genre_match[1] }
        Press.new(command: "#{BUTTONS[key].last} #{genre.downcase}", screen: nil) if genre
      elsif SUBMENUS.include?(key) && FILTERS[key].key?(filter)
        Press.new(command: [ BUTTONS[key].last, FILTERS[key][filter].last ].compact.join(" "), screen: nil)
      elsif BUTTONS.key?(key) && filter.nil?
        Press.new(command: BUTTONS[key].last, screen: nil)
      end
    end

    # With the chat, also the way to the rest of its menu (BotMenu).
    def main(chat)
      rows = BUTTONS.map { |key, (label, _)| button(label, key) }.each_slice(2).to_a
      html(TEXT, rows + (chat ? BotMenu.rows_under_camerton(chat) : []))
    end

    def filter_button(name, key)
      button(FILTERS.fetch(name).fetch(key).first, "#{name}:#{key}")
    end

    def genres_screen(name, chat)
      label = BUTTONS.fetch(name).first
      genres = chat ? genre_names(chat) : []
      rows = genres.map { |genre| button(genre, "#{name}:g#{genre_hash(genre)}") }.each_slice(2).to_a
      rows << [ button("« Назад", name) ]
      text = genres.any? ? "#{label} — який жанр?" : "#{label}: ще нема релізів із жанром з Discogs."
      html(text, rows)
    end

    def genre_names(chat)
      Genres.new(chat: chat).genre_names
    end

    def genre_hash(genre)
      Digest::SHA1.hexdigest(genre)[0, 8]
    end

    def button(label, data)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "menu:#{data}")
    end

    def html(text, rows)
      Response::Html.new(text: text, markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows))
    end
  end
end
