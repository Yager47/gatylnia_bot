require "telegram/bot"

module Camerton
  # The Camerton menu: "/menu" or a bare "@bot" in a chat with Camerton on
  # posts a message with a button for each command that takes no arguments.
  # A press (CallbackQueryHandler) runs that command through
  # Response::BotCommand for whoever pressed, as if they had typed "@bot
  # <command>", and posts the answer as a new message. Anyone may press.
  #
  # "Шо послухати" and "Шо переслухати" instead turn the menu message into
  # their sub-menu: Усе, Пісні, Альбоми, which run the list and turn the
  # menu back; Жанри / Артисти, which fills the presser's input with "@bot
  # шо послухати " to finish with a genre or artist (Telegram's
  # switch_inline_query_current_chat: no press reaches the bot, so the menu
  # stays on the sub-menu); and « Назад. "Топ" and "Дно" open one too: Усе,
  # Пісні, Альбоми, За тиждень, За місяць, За рік (one filter per press; a
  # mix like "топ альбоми за рік" is still typed). It's one message, so
  # everyone sees the screen whoever pressed last left it on.
  module Menu
    # What a press does: run `command` (after "@bot"), if any, then show
    # `screen` on the menu message, if any.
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
      "guess" => [ "🎯 Вгадай альбом", "вгадай альбом" ],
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
      "month" => [ "За місяць", "за місяць" ],
      "year" => [ "За рік", "за рік" ]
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
    # The sub-menus with a 🔎 Жанри / Артисти button.
    SEARCHABLE = %w[to_listen relisten].freeze

    module_function

    # The main menu, or a sub-menu (SUBMENUS), as a Response::Html.
    def screen(name = MAIN)
      return main if name == MAIN

      label, command = BUTTONS.fetch(name)
      filters = FILTERS.fetch(name)
      rows = [
        [ filter_button(name, "all") ],
        KIND_FILTERS.keys.excluding("all").map { |key| filter_button(name, key) },
        PERIOD_FILTERS.keys.select { |key| filters.key?(key) }.map { |key| filter_button(name, key) },
        (search_button(command) if SEARCHABLE.include?(name)),
        [ button("« Назад", MAIN) ]
      ].compact.reject(&:empty?)
      html("#{label} — які саме?", rows)
    end

    def message
      screen(MAIN)
    end

    # What a pressed button's callback data asks for, or nil when it isn't
    # a menu button.
    def press(data)
      match = CALLBACK_DATA.match(data.to_s)
      return unless match

      key, filter = match.captures
      if key == MAIN && filter.nil?
        Press.new(command: nil, screen: MAIN)
      elsif SUBMENUS.include?(key) && filter.nil?
        Press.new(command: nil, screen: key)
      elsif SUBMENUS.include?(key) && FILTERS[key].key?(filter)
        Press.new(command: [ BUTTONS[key].last, FILTERS[key][filter].last ].compact.join(" "), screen: MAIN)
      elsif BUTTONS.key?(key) && filter.nil?
        Press.new(command: BUTTONS[key].last, screen: nil)
      end
    end

    def main
      html(TEXT, BUTTONS.map { |key, (label, _)| button(label, key) }.each_slice(2).to_a)
    end

    def filter_button(name, key)
      button(FILTERS.fetch(name).fetch(key).first, "#{name}:#{key}")
    end

    def search_button(command)
      [ Telegram::Bot::Types::InlineKeyboardButton.new(text: "🔎 Жанри / Артисти", switch_inline_query_current_chat: "#{command} ") ]
    end

    def button(label, data)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "menu:#{data}")
    end

    def html(text, rows)
      Response::Html.new(text: text, markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows))
    end
  end
end
