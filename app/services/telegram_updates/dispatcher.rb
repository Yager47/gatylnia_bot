module TelegramUpdates
  # Routes an update payload to its handler. Returns false for updates the
  # bot doesn't handle: unsupported types, anything outside group chats, and
  # messages not sent by a person (anonymous admins, channels).
  class Dispatcher
    COMMANDS = { "ping" => Commands::Ping }.freeze
    GROUP_CHAT_TYPES = %w[group supergroup].freeze

    def initialize(payload)
      @update = payload.with_indifferent_access
    end

    def call
      return false unless group_chat?

      if @update[:callback_query].present?
        return CallbackQueryHandler.new(@update[:callback_query]).call
      elsif @update[:message_reaction].present?
        MessageReactionHandler.new(@update[:message_reaction]).call
      elsif @update[:message_reaction_count].present?
        MessageReactionHandler.new(@update[:message_reaction_count], count_mode: true).call
      elsif @update[:message] && @update[:message][:new_chat_title].present?
        NewChatTitle.new(@update[:message]).call
      elsif (migration = chat_migration)
        migration.call
      elsif not_from_a_person?
        return false
      elsif command
        reply_to_command
      elsif message.present?
        MessageHandler.new(message).call
      else
        return false
      end

      true
    end

    private

    def message
      @update[:message] || @update[:edited_message]
    end

    def group_chat?
      source = message || @update[:message_reaction] || @update[:message_reaction_count] || @update.dig(:callback_query, :message)
      GROUP_CHAT_TYPES.include?(source&.dig(:chat, :type))
    end

    # The group → supergroup service messages: migrate_to_chat_id in the old
    # group (from the admin who upgraded it), migrate_from_chat_id in the new
    # supergroup (from GroupAnonymousBot, with sender_chat, so it must be
    # routed before not_from_a_person?).
    def chat_migration
      service = @update[:message]
      return unless service

      chat_id = service.dig(:chat, :id)
      at = service[:date] ? Time.zone.at(service[:date]) : Time.current
      if service[:migrate_to_chat_id].present?
        ChatMigration.new(from: chat_id, to: service[:migrate_to_chat_id], at: at)
      elsif service[:migrate_from_chat_id].present?
        ChatMigration.new(from: service[:migrate_from_chat_id], to: chat_id, at: at)
      end
    end

    # Messages sent on behalf of a chat carry sender_chat: anonymous admins
    # (from GroupAnonymousBot, as the group) and linked channels (posts and
    # automatic forwards, the latter "from" Telegram's 777000).
    def not_from_a_person?
      message.present? && message[:sender_chat].present?
    end

    # Only new messages: an edited "/ping" doesn't reply again.
    def command
      return unless @update[:message]

      @command ||= COMMANDS[Command.parse(@update[:message])]
    end

    def reply_to_command
      TelegramClient.build.api.send_message(chat_id: @update[:message][:chat][:id], text: command.new.call)
    end
  end
end
