require "telegram/bot"

# A press of an inline button under one of the bot's messages in a group
# chat (a callback query). A duel's button (Duels::Press) works in any
# chat; the rest need Camerton on. A Camerton::Menu
# button runs its command for the presser and posts the answer as a new
# message, and may switch the menu message to another screen. A release
# menu button (Camerton::ReleaseMenu) does the same for its share, the
# share only of the chat pressed in. A list page
# button (Camerton::ListPages) edits the message to the page pressed, and
# its chat history row follows, when the presser is who asked for the list.
# A "вгадай альбом" button (Camerton::GuessAlbum) counts only for the
# player: an album edits the message to the answer, 🎯 Ще раз posts the next
# round as a new message.
# Every press is answered, ours or not, so the button stops spinning; a
# retry's answer comes too late and is only logged.
# Returns whether the press was ours.
class CallbackQueryHandler
  def initialize(callback_query, client: TelegramClient.build)
    @query = callback_query
    @client = client
  end

  def call
    chat = Chat.find_by(telegram_id: message.dig(:chat, :id).to_s)
    return duel(chat) if chat && Duels::Press.ours?(@query[:data])

    answer
    return false unless chat&.camerton_enabled? && message[:message_id]

    press = Camerton::Menu.press(@query[:data], chat: chat)
    return menu(chat, press) if press

    release_press = Camerton::ReleaseMenu.press(@query[:data])
    return release_menu(chat, release_press) if release_press
    return guess(chat) if Camerton::GuessAlbum.ours?(@query[:data])

    turn_page(chat)
  end

  private

  # Telegram leaves the message out when it's too old to show; its chat stays.
  def message
    @query[:message] || {}
  end

  # Answered once the press is dealt with: the answer tells the presser,
  # and nobody else, what it did.
  def duel(chat)
    result = Duels::Press.new(chat: chat, user: presser, data: @query[:data]).call
    answer(result&.toast)
    edit(chat, result.html) if result&.html
    result.present?
  end

  def menu(chat, press)
    run(chat, press.command) if press.command
    edit(chat, Camerton::Menu.screen(press.screen, chat: chat)) if press.screen
    true
  end

  # As if the presser had typed "@bot <command>": they become a chat member.
  def run(chat, command)
    outcome = Response::BotCommand.new(user: member(chat), chat: chat, text: "#{BotMention.text} #{command}").call
    deliver(chat, outcome)
  end

  # Only a share of this chat: callback data can be forged.
  def release_menu(chat, press)
    share = chat.release_shares.find_by(id: press.share_id)
    return false unless share

    deliver(chat, Camerton::ReleaseMenu.answer(share: share, action: press.action, user: member(chat))) if press.action
    edit(chat, Camerton::ReleaseMenu.screen(share, press.screen)) if press.screen
    true
  end

  # The presser, made a chat member if they weren't one.
  def member(chat)
    ChatMembers::Resolver.new(chat: chat, from: @query[:from]).call
  end

  def deliver(chat, outcome)
    Response::Delivery.new(chat: chat).call(outcome) if Response.answer?(outcome)
  end

  def guess(chat)
    press = Camerton::GuessAlbum.press(chat: chat, user: presser, data: @query[:data])
    return false unless press

    edit(chat, press.edit) if press.edit
    Response::Delivery.new(chat: chat).call(press.post) if press.post
    true
  end

  def turn_page(chat)
    page = Camerton::ListPages.turn(chat: chat, user: presser, data: @query[:data])
    return false unless page

    edit(chat, page)
    true
  end

  # Nil when the bot doesn't know who pressed.
  def presser
    User.find_by(telegram_id: @query.dig(:from, :id).to_s)
  end

  # Replaces the pressed message with `html` (a Response::Html) and its buttons.
  def edit(chat, html)
    record = chat.messages.find_by(telegram_message_id: message[:message_id]) ||
      chat.messages.build(role: :assistant, telegram_message_id: message[:message_id])
    record.content = html.text
    record.save! if record.persisted?

    ChatMessenger.new(chat: chat, client: @client).edit(record, parse_mode: "HTML", link_preview: false, reply_markup: html.markup)
  end

  # text: a short note only the presser sees.
  def answer(text = nil)
    @client.api.answer_callback_query(**{ callback_query_id: @query[:id], text: text }.compact)
  rescue Telegram::Bot::Exceptions::ResponseError => e
    Rails.logger.warn("[CallbackQueryHandler] Couldn't answer callback query: #{e.message}")
  end
end
