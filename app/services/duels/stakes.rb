module Duels
  # The жмихкоїни of a duel. Call with the duel's row locked.
  class Stakes
    def initialize(duel)
      @duel = duel
      @bank = Zhmykhcoins::Bank.new(duel.chat)
    end

    # Takes both stakes, or neither and returns false when a balance no
    # longer covers it. Locks the players always in the same order.
    def hold
      @bank.open
      User.transaction do
        User.where(id: @duel.players.map(&:id)).order(:id).lock.load
        next false if @duel.players.any? { |player| @bank.balance(player) < @duel.stake }

        @duel.players.each { |player| give(player, -@duel.stake, "ставка") }
        true
      end
    end

    # Both stakes.
    def pay_winner
      give(@duel.winner, @duel.stake * 2, "перемога")
    end

    def return_all
      @duel.players.each { |player| give(player, @duel.stake, "ставка назад") }
    end

    private

    def give(player, amount, what)
      player.points.create!(chat: @duel.chat, amount: amount, reason: reason(what), created_at: paid_at)
    end

    def reason(what)
      "Дуель №#{@duel.id}: #{what}"
    end

    # Old жмихкоїни stay old: stakes held before NEW_RULES_FROM are paid out
    # as of then, or a duel over New Year's midnight would turn them into
    # new ones.
    def paid_at
      now = Time.current
      return now unless Zhmykhcoins.new_rules?

      held_at = Point.where(chat: @duel.chat, user: @duel.challenger, reason: reason("ставка")).minimum(:created_at)
      held_at && held_at < Zhmykhcoins::NEW_RULES_FROM ? Zhmykhcoins::NEW_RULES_FROM - 1.second : now
    end
  end
end
