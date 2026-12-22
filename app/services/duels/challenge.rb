module Duels
  # The command that starts a duel. A responder: posts the offer itself, so
  # the duel knows its message (Expiry edits it), and returns STOP; or
  # returns why there's no duel.
  class Challenge
    include Response::Responder

    WORD = "дуель".freeze
    USAGE = "Дуель: «#{WORD} 100» відповіддю на повідомлення суперника або #{BotMention.text} #{WORD} @нік 100".freeze

    # text: lowercased. reply_to_message: the Telegram message it replies to.
    def initialize(user:, text:, chat:, reply_to_message: nil)
      @user = user
      @text = text.strip
      @chat = chat
      @reply_to_message = reply_to_message
    end

    def call
      return unless Zhmykhcoins.new_rules?

      username, stake = parse
      return unless stake
      return reply(USAGE) unless stake.positive? && (username || @reply_to_message)

      opponent = find_opponent(username)
      return reply("Такої людини тут нема, битись нема з ким.") unless opponent
      return reply("Сам із собою? Це не дуель, це терапія.") if opponent == @user

      poorest = [ @user, opponent ].min_by { |player| bank.balance(player) }
      return reply(too_poor(poorest)) if bank.balance(poorest) < stake

      offer(opponent, stake)
      Response::STOP
    end

    private

    # [username or nil, stake]; a stake of 0 asks for the usage, nil means
    # the text isn't ours. Without the mention only a reply of exactly
    # "дуель 100" is, so talking about duels starts none.
    def parse
      command = @text[/\A#{Regexp.escape(BotMention.text.downcase)}\s+(.+)/m, 1]
      return [ nil, @text[/\A#{WORD} (\d+)\z/, 1]&.to_i ] if command.nil? && @reply_to_message
      return unless command&.match?(/\A#{WORD}(\s|\z)/)

      match = command.match(/\A#{WORD}(?:\s+@(\w+))?\s+(\d+)\z/)
      match ? [ match[1], match[2].to_i ] : [ nil, 0 ]
    end

    def find_opponent(username)
      return @chat.users.find_by("LOWER(users.username) = ?", username) if username

      @chat.users.find_by(telegram_id: @reply_to_message.dig(:from, :id).to_s)
    end

    def bank
      @bank ||= Zhmykhcoins::Bank.new(@chat)
    end

    def too_poor(player)
      "Не вийде: #{@chat.member_names.name(player)} має лише #{Zhmykhcoins.count(bank.balance(player))}."
    end

    def offer(opponent, stake)
      duel = @chat.duels.create!(challenger: @user, opponent: opponent, stake: stake, status: :offered, round: 1, expires_at: TIME_TO_ANSWER.from_now)
      screen = Screen.new(duel).html
      message = @chat.messages.create!(role: :assistant, content: screen.text)
      ChatMessenger.new(chat: @chat).deliver(message, parse_mode: "HTML", link_preview: false, reply_markup: screen.markup)
      duel.update!(telegram_message_id: message.telegram_message_id)
      ExpireDuelJob.set(wait_until: duel.expires_at).perform_later(duel)
    end
  end
end
