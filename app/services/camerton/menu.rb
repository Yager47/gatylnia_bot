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
  # stays on the sub-menu); and « Назад. It's one message, so everyone sees
  # the screen whoever pressed last left it on.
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

    # The main-menu keys that open a sub-menu instead of running at once.
    SUBMENUS = %w[to_listen relisten].freeze
    # Sub-menu filter key => [button label, words after the command].
    FILTERS = {
      "all" => [ "Усе", nil ],
      "song" => [ "🎵 Пісні", "пісні" ],
      "album" => [ "💿 Альбоми", "альбоми" ]
    }.freeze

    module_function

    # The main menu, or a sub-menu (SUBMENUS), as a Response::Html.
    def screen(name = MAIN)
      return main if name == MAIN

      label, command = BUTTONS.fetch(name)
      rows = [
        [ button(FILTERS["all"].first, "#{name}:all") ],
        FILTERS.except("all").map { |key, (filter_label, _)| button(filter_label, "#{name}:#{key}") },
        [ Telegram::Bot::Types::InlineKeyboardButton.new(text: "🔎 Жанри / Артисти", switch_inline_query_current_chat: "#{command} ") ],
        [ button("« Назад", MAIN) ]
      ]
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
      elsif SUBMENUS.include?(key) && FILTERS.key?(filter)
        Press.new(command: [ BUTTONS[key].last, FILTERS[filter].last ].compact.join(" "), screen: MAIN)
      elsif BUTTONS.key?(key) && filter.nil?
        Press.new(command: BUTTONS[key].last, screen: nil)
      end
    end

    def main
      html(TEXT, BUTTONS.map { |key, (label, _)| button(label, key) }.each_slice(2).to_a)
    end

    def button(label, data)
      Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "menu:#{data}")
    end

    def html(text, rows)
      Response::Html.new(text: text, markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows))
    end
  end
end
