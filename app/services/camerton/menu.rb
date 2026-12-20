require "telegram/bot"

module Camerton
  # The Camerton menu: "/menu" or a bare "@bot" in a chat with Camerton on
  # posts a message with a button for each command that takes no arguments.
  # A press (CallbackQueryHandler) runs that command through
  # Response::BotCommand for whoever pressed, as if they had typed "@bot
  # <command>", and posts the answer as a new message; the menu stays for
  # the next press. Anyone may press.
  module Menu
    TEXT = "🎚 Камертон — що показати?".freeze
    CALLBACK_DATA = /\Amenu:(\w+)\z/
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
      "help" => [ "🆘 Рятуй", "рятуй" ]
    }.freeze

    module_function

    def message
      rows = BUTTONS.map do |key, (label, _)|
        Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: "menu:#{key}")
      end
      Response::Html.new(text: TEXT, markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows.each_slice(2).to_a))
    end

    # The command a pressed button's callback data names, or nil.
    def command(data)
      match = CALLBACK_DATA.match(data.to_s)
      match && BUTTONS[match[1]]&.last
    end
  end
end
