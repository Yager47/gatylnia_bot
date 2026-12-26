require "telegram/bot"

# What "/menu" or a bare "@bot" opens in a chat (Response::BotCommand):
#   default mode               - Gatylnia::Menu
#   default mode and Camerton  - a first step to pick one of the two
#   Camerton, any other mode   - Camerton::Menu, with a 💰 Жмихкоїни button
#                                in accountant mode
#   accountant mode alone      - the жмихкоїни screen
# A menu is one message that turns into other screens when pressed
# (CallbackQueryHandler), so everyone sees the screen whoever pressed last
# left it on. It's deleted once a command is picked, except
# rock-paper-scissors, which stays for another go.
module BotMenu
  START_DATA = "gm:start".freeze
  TEXT = "Що відкрити?".freeze

  module_function

  # A Response::Html, or nil when the chat has no menu (quiet mode without
  # Camerton).
  def start(chat)
    if chat.default?
      chat.camerton_enabled? ? choice : Gatylnia::Menu.screen("main", chat: chat)
    elsif chat.camerton_enabled?
      Camerton::Menu.message(chat: chat)
    elsif chat.accountant?
      Gatylnia::Menu.screen("coins", chat: chat)
    end
  end

  # Whether the chat's menu begins with the choice.
  def choice?(chat)
    chat.default? && chat.camerton_enabled?
  end

  def choice
    html(TEXT, [ [ button("🚽 Гатильня", "gm:main"), button("🎵 Камертон", "menu:main") ] ])
  end

  # Under Camerton's main menu: the way to the rest of the chat's menu.
  def rows_under_camerton(chat)
    return [ back(START_DATA) ] if choice?(chat)

    chat.accountant? ? [ [ button("💰 Жмихкоїни", "gm:coins") ] ] : []
  end

  def back(data)
    [ button("« Назад", data) ]
  end

  def button(label, data)
    Telegram::Bot::Types::InlineKeyboardButton.new(text: label, callback_data: data)
  end

  def html(text, rows)
    Response::Html.new(text: text, markup: Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: rows))
  end
end
