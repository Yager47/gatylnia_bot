module Duels
  # Closes a duel nobody finished in time and returns the held stakes.
  class Expiry
    def initialize(duel)
      @duel = duel
    end

    # The stakes go back before the message is edited: if Telegram refuses
    # the edit, only the message is out of date (a press then fixes it).
    def call
      return unless @duel.with_lock { @duel.overdue? && close }

      message = @duel.chat.messages.find_by(telegram_message_id: @duel.telegram_message_id)
      return unless message

      message.update!(content: Screen.new(@duel).html.text)
      ChatMessenger.new(chat: @duel.chat).edit(message, parse_mode: "HTML", link_preview: false)
    end

    # Call with the duel's row locked.
    def close
      Stakes.new(@duel).return_all if @duel.playing?
      @duel.expired!
    end
  end
end
