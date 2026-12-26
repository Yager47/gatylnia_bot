require "cgi"
require "telegram/bot"

class ChatMessenger
  # Telegram allows 4096 characters (UTF-16 units, so an emoji counts as two);
  # longer content goes out as several messages. For HTML, Telegram counts the
  # text after parsing, so tags and link URLs don't count.
  MAX_LENGTH = 4000
  # Edit errors that leave nothing to do: the text is already this, or the
  # message was deleted.
  STALE_EDIT = /message is not modified|message to edit not found/
  ALREADY_DELETED = /message to delete not found/

  def initialize(chat:, client: TelegramClient.build)
    @chat = chat
    @bot = client
  end

  # reply_to: a Telegram message id to answer in a thread. Still sent if that
  # message was deleted in the meantime.
  # parse_mode: "HTML" when the content is Telegram HTML (links, mentions).
  # link_preview: false hides the card Telegram adds for the first link.
  # reply_markup: inline buttons, under the last part.
  # Long content is split at blank lines, else at line breaks (HTML tags never
  # span lines here); the message keeps the first part's id, and only that
  # part is threaded.
  def deliver(message, reply_to: nil, parse_mode: nil, link_preview: true, reply_markup: nil)
    return if message.content.blank?

    @html = parse_mode == "HTML"
    parts = chunks(message.content)
    ids = parts.each_with_index.map do |text, index|
      send_text(text, reply_to: (reply_to if index.zero?), parse_mode: parse_mode, link_preview: link_preview,
        reply_markup: (reply_markup if index == parts.size - 1))
    end
    message.update!(telegram_message_id: ids.first) if ids.first
  end

  # Sends the image at path as a photo; the message (its content is what
  # the chat history keeps of it) gets its id.
  def deliver_photo(message, path, content_type: "image/png")
    params = { chat_id: @chat.telegram_id, photo: Faraday::Multipart::FilePart.new(path, content_type) }
    message.update!(telegram_message_id: extract_message_id(@bot.api.send_photo(**params)))
  rescue Telegram::Bot::Exceptions::ResponseError => e
    raise unless (migrated = migrate(e))

    @chat = migrated
    retry
  end

  # Forwards a message from another chat (or this one); the message (its
  # content is what the chat history keeps of it) gets the copy's id.
  # Telegram refuses with a 400 if the original was deleted or the chat
  # doesn't allow forwarding.
  def forward(message, from_chat_id:, message_id:)
    params = { chat_id: @chat.telegram_id, from_chat_id: from_chat_id, message_id: message_id }
    message.update!(telegram_message_id: extract_message_id(@bot.api.forward_message(**params)))
  rescue Telegram::Bot::Exceptions::ResponseError => e
    raise unless (migrated = migrate(e))

    @chat = migrated
    retry
  end

  # Replaces the text of a message already sent (one that fit in a single
  # Telegram message) with its current content. reply_markup: its buttons
  # from now on; without it, any buttons it had are removed.
  def edit(message, parse_mode: nil, link_preview: true, reply_markup: nil)
    params = { chat_id: @chat.telegram_id, message_id: message.telegram_message_id, text: message.content }
    params[:parse_mode] = parse_mode if parse_mode
    params[:reply_markup] = reply_markup if reply_markup
    params[:link_preview_options] = Telegram::Bot::Types::LinkPreviewOptions.new(is_disabled: true) unless link_preview

    @bot.api.edit_message_text(**params)
  rescue Telegram::Bot::Exceptions::ResponseError => e
    raise unless STALE_EDIT.match?(e.data["description"].to_s)
  end

  # Deletes a message the bot sent. Returns whether it's gone: Telegram
  # refuses once it's 48 hours old, unless the bot is an admin who may delete
  # messages. Never raises on a failed call: it's only tidying up, and
  # failing the job would undo or repeat what was already answered.
  def delete(message_id)
    @bot.api.delete_message(chat_id: @chat.telegram_id, message_id: message_id)
    true
  rescue Telegram::Bot::Exceptions::ResponseError, Faraday::Error => e
    return true if ALREADY_DELETED.match?(e.message)

    Rails.logger.warn("[ChatMessenger] Couldn't delete message #{message_id}: #{e.message}")
    false
  end

  private

  def send_text(text, reply_to:, parse_mode:, link_preview:, reply_markup:)
    params = { chat_id: @chat.telegram_id, text: text }
    params[:parse_mode] = parse_mode if parse_mode
    params[:reply_markup] = reply_markup if reply_markup
    params[:link_preview_options] = Telegram::Bot::Types::LinkPreviewOptions.new(is_disabled: true) unless link_preview
    if reply_to
      params[:reply_parameters] = Telegram::Bot::Types::ReplyParameters.new(message_id: reply_to, allow_sending_without_reply: true)
    end

    extract_message_id(@bot.api.send_message(**params))
  rescue Telegram::Bot::Exceptions::ResponseError => e
    raise unless (migrated = migrate(e))

    @chat = migrated
    retry
  end

  # Telegram rejects a send to a group that became a supergroup, naming the
  # new id. Migrates the chat (see ChatMigration) and returns it, or nil if
  # that isn't the error or the chat couldn't be migrated. Another process
  # may have migrated it already, leaving @chat stale.
  def migrate(error)
    new_id = error.data.dig("parameters", "migrate_to_chat_id")
    return unless new_id && new_id.to_s != @chat.telegram_id.to_s

    ChatMigration.new(from: @chat.telegram_id, to: new_id).call ||
      Chat.find_by(id: @chat.id, telegram_id: new_id.to_s)
  end

  def chunks(text)
    return [ text ] if visible_length(text) <= MAX_LENGTH

    pack(text.split("\n\n"), "\n\n") do |paragraph|
      pack(paragraph.split("\n"), "\n") { |line| line.scan(/.{1,#{MAX_LENGTH}}/m) }
    end
  end

  # Joins pieces greedily into chunks of at most MAX_LENGTH. A piece too long
  # on its own is first broken up by the block. That cut is by raw length, so
  # it could split an HTML tag; no HTML reply has a 4000-character line.
  def pack(pieces, separator, &break_up)
    pieces.flat_map { |piece| visible_length(piece) > MAX_LENGTH ? break_up.call(piece) : [ piece ] }
          .each_with_object([]) do |piece, chunks|
            if chunks.any? && visible_length(chunks.last) + separator.length + visible_length(piece) <= MAX_LENGTH
              chunks.last << separator << piece
            else
              chunks << piece.dup
            end
          end
  end

  # What Telegram counts: for HTML, the text without tags, entities decoded.
  def visible_length(text)
    return text.length unless @html

    CGI.unescapeHTML(text.gsub(/<[^>]*>/, "")).length
  end

  def extract_message_id(result)
    return result.message_id if result.respond_to?(:message_id)

    payload = result.is_a?(Hash) ? result : result.to_h
    payload.dig("result", "message_id") || payload["message_id"]
  end
end
