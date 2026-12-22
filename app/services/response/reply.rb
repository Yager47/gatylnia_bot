module Response
  # Replying to someone's message with a signed number gives ("+200") or
  # takes ("-100") that many жмихкоїни; a bare "100" is just a message.
  # Each member can give or take DAILY_BUDGET in total per chat per day:
  # +300 and -200 use it all up. A number bigger than what's left gives (or
  # takes) only what's left and says so.
  #
  # From Zhmykhcoins::NEW_RULES_FROM: Zhmykhcoins::Transfer's rules instead.
  class Reply
    include Responder

    DAILY_BUDGET = 500
    # The replied-to message is quoted as the reason up to this many
    # characters; the Point keeps the full text.
    REASON_QUOTE_LIMIT = 100
    SIGNED_NUMBER = /\A[+-]\d+\z/
    BUDGET_GONE = "Пʼятихатку жмихкоїнів на сьогодні вже вʼєбано, приходь завтра".freeze

    # What user can still give or take in chat today; "@bot мій ліміт"
    # shows it too. Time.current is in the app time zone (Kyiv), so the day
    # starts at Kyiv midnight.
    def self.left_today(user, chat)
      DAILY_BUDGET - user.given_points.where(chat: chat, created_at: Time.current.all_day).sum(Arel.sql("ABS(amount)"))
    end

    def initialize(user:, text:, chat:, reply_to_message:)
      @user = user
      @text = text
      @chat = chat
      @reply_to_message = reply_to_message
    end

    def call
      return unless @reply_to_message

      signed = @text.strip[SIGNED_NUMBER]
      return unless signed

      # Base 10, so "+08" isn't read as a broken octal number.
      amount = Integer(signed, 10)
      return if amount.zero?

      # A replied-to channel post has no author ("from"), so no one to reward.
      receiver_id = @reply_to_message.dig(:from, :id)
      return unless receiver_id

      receiver = User.find_by(telegram_id: receiver_id)
      return if !receiver || @user == receiver

      reply(Zhmykhcoins.new_rules? ? transfer(receiver, amount) : give(receiver, amount))
    end

    private

    # Locks the giver's row so two numbers sent at once can't both fit into
    # what's left of the budget.
    def give(receiver, asked)
      @user.with_lock do
        left = self.class.left_today(@user, @chat)
        next BUDGET_GONE if left.zero?

        amount = asked.clamp(-left, left)
        point = receiver.points.create!(amount: amount, giver: @user, reason: @reply_to_message[:text], chat: @chat)
        answer = point_answer(point, receiver)
        amount == asked ? answer : "#{answer}\n\n#{partial_note(amount, asked)}"
      end
    end

    def transfer(receiver, asked)
      reason = @reply_to_message[:text]
      result = Zhmykhcoins::Transfer.new(giver: @user, receiver: receiver, chat: @chat, reason: reason).call(asked)
      return refusal(result, receiver, asked) if result.amount.zero?

      [ answer(result.amount, reason, receiver), cut_note(result, asked), paid_note(result) ].compact.join("\n\n")
    end

    def refusal(result, receiver, asked)
      return "Безкоштовна сотня на сьогодні вже роздана, а своїх у тебе нуль. Приходь завтра" if asked.positive?
      return "#{@chat.member_names.name(receiver)} вже на нулі, забирати нема шо" if result.nothing_to_take

      "Забрати коштує половину, а в тебе нуль"
    end

    def cut_note(result, asked)
      return if result.amount == asked

      "#{result.amount.positive? ? 'Дав' : 'Забрав'} #{result.amount.abs} з #{asked.abs}, на більше не вистачає"
    end

    def paid_note(result)
      return if result.paid.zero?

      "З твоєї кишені: #{result.paid}, лишилось #{Zhmykhcoins.count(result.left)}"
    end

    def point_answer(point, receiver)
      answer(point.amount, point.reason, receiver)
    end

    def answer(amount, reason, receiver)
      response = "#{@chat.member_names.name(receiver)} отримує #{Zhmykhcoins.count(amount, signed: true)}"
      response += " по причині: \n\"#{quote(reason)}\"" if reason.present?
      response
    end

    def quote(reason)
      return reason if reason.length <= REASON_QUOTE_LIMIT

      "#{reason[0, REASON_QUOTE_LIMIT]}..."
    end

    # "Дав 100 з 300, ..." for a give, "Забрав 100 з 300, ..." for a take.
    def partial_note(amount, asked)
      verb = amount.positive? ? "Дав" : "Забрав"
      "#{verb} #{amount.abs} з #{asked.abs}, бо це все, що в тебе лишалось на сьогодні"
    end
  end
end
