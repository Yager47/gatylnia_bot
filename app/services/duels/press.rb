module Duels
  # A press of a duel's button (CallbackQueryHandler). Only the opponent
  # answers the offer, only the two players pick, and a pick is final.
  class Press
    DATA = /\Aduel:(\d+):(\d+):(yes|no|rock|paper|scissors)\z/

    # toast: shown to the presser alone. html: what the duel's message
    # becomes, or nil to leave it.
    Result = Data.define(:toast, :html) do
      def initialize(toast:, html: nil)
        super
      end
    end

    def self.ours?(data)
      DATA.match?(data.to_s)
    end

    # user: who pressed, nil when the bot doesn't know them.
    def initialize(chat:, user:, data:)
      @chat = chat
      @user = user
      @id, @round, @action = DATA.match(data).captures
    end

    # Nil when the chat has no such duel (callback data can be forged). The
    # duel row lock makes two presses at once take turns.
    def call
      duel = @chat.duels.find_by(id: @id)
      return unless duel

      duel.with_lock do
        Expiry.new(duel).close if duel.overdue?
        next show(duel, "Ця дуель уже закінчилась") unless duel.live?
        next Result.new(toast: "Це не твоя дуель") unless duel.players.include?(@user)

        duel.offered? ? answer_offer(duel) : pick(duel)
      end
    end

    private

    def answer_offer(duel)
      return Result.new(toast: "Чекаємо на відповідь суперника") unless @user == duel.opponent

      case @action
      when "yes" then accept(duel)
      when "no"
        duel.declined!
        show(duel, "Ну ок")
      end
    end

    def accept(duel)
      unless Stakes.new(duel).hold
        duel.cancelled!
        return show(duel, "Комусь не вистачає на ставку")
      end

      extend_time(duel, status: :playing)
      show(duel, "Обирай зброю")
    end

    def pick(duel)
      return show(duel, "Дуель уже йде") unless Duel::BEATS.key?(@action)
      return show(duel, "Це кнопка з минулого раунду") unless @round.to_i == duel.round
      return Result.new(toast: "Ти вже з вибором: #{Screen::PICKS.fetch(duel.pick_of(@user))}") if duel.pick_of(@user)

      duel.update!((@user == duel.challenger ? :challenger_pick : :opponent_pick) => @action)
      toast = "Твій вибір: #{Screen::PICKS.fetch(@action)}"
      return show(duel, toast) unless duel.challenger_pick && duel.opponent_pick
      return replay(duel, toast) if duel.challenger_pick == duel.opponent_pick

      finish(duel)
      show(duel, toast)
    end

    def replay(duel, toast)
      drawn = Screen::PICKS.fetch(duel.challenger_pick)
      extend_time(duel, round: duel.round + 1, challenger_pick: nil, opponent_pick: nil)
      show(duel, toast, note: "Нічия, в обох #{drawn}. Ще раз!")
    end

    def finish(duel)
      challenger_wins = Duel::BEATS.fetch(duel.challenger_pick) == duel.opponent_pick
      duel.update!(status: :finished, winner: challenger_wins ? duel.challenger : duel.opponent)
      Stakes.new(duel).pay_winner
    end

    def extend_time(duel, **changes)
      duel.update!(expires_at: TIME_TO_ANSWER.from_now, **changes)
      ExpireDuelJob.set(wait_until: duel.expires_at).perform_later(duel)
    end

    def show(duel, toast, note: nil)
      Result.new(toast: toast, html: Screen.new(duel, note: note).html)
    end
  end
end
