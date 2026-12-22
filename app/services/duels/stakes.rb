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
      player.points.create!(chat: @duel.chat, amount: amount, reason: "Дуель №#{@duel.id}: #{what}")
    end
  end
end
