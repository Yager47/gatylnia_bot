require "telegram/bot"

# A press of an inline button under one of the bot's messages in a group
# chat (a callback query). The only buttons so far are Camerton's list pages
# (Camerton::ListPages): the message is edited to the page pressed, and its
# chat history row follows, when the presser is who asked for the list. Every press is answered, ours or not, so the
# button stops spinning; a retry's answer comes too late and is only logged.
# Returns whether the press was ours.
class CallbackQueryHandler
  def initialize(callback_query, client: TelegramClient.build)
    @query = callback_query
    @client = client
  end

  def call
    answer
    chat = Chat.find_by(telegram_id: message.dig(:chat, :id).to_s)
    return false unless chat&.camerton_enabled? && message[:message_id]

    presser = User.find_by(telegram_id: @query.dig(:from, :id).to_s)
    page = Camerton::ListPages.turn(chat: chat, user: presser, data: @query[:data])
    return false unless page

    edit(chat, page)
    true
  end

  private

  # Telegram leaves the message out when it's too old to show; its chat stays.
  def message
    @query[:message] || {}
  end

  def edit(chat, page)
    record = chat.messages.find_by(telegram_message_id: message[:message_id]) ||
      chat.messages.build(role: :assistant, telegram_message_id: message[:message_id])
    record.content = page.text
    record.save! if record.persisted?

    ChatMessenger.new(chat: chat, client: @client).edit(record, parse_mode: "HTML", link_preview: false, reply_markup: page.markup)
  end

  def answer
    @client.api.answer_callback_query(callback_query_id: @query[:id])
  rescue Telegram::Bot::Exceptions::ResponseError => e
    Rails.logger.warn("[CallbackQueryHandler] Couldn't answer callback query: #{e.message}")
  end
end
