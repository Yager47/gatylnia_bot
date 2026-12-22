module Zhmykhcoins
  # Giving and taking by the rules from NEW_RULES_FROM. The first
  # FREE_A_DAY жмихкоїни a member gives in a Kyiv day, over all the bank's
  # chats, are created from nothing; the rest come out of their own balance.
  # Taking costs the taker half of what they take, rounded up, and what's
  # paid is gone. Neither balance goes below zero: a number too big for them
  # is cut down to what's possible.
  class Transfer
    FREE_A_DAY = 100

    # amount: what the receiver got (negative when taken), 0 when nothing
    # was possible. paid: what it cost the giver. left: the giver's balance
    # after it. nothing_to_take: the receiver was at zero already.
    Result = Data.define(:amount, :paid, :left, :nothing_to_take)

    def self.free_left(user, bank)
      given = Point.where(chat: bank.chats, giver: user, created_at: Time.current.all_day).where("amount > 0").sum(:amount)
      [ FREE_A_DAY - given, 0 ].max
    end

    def initialize(giver:, receiver:, chat:, reason:)
      @giver = giver
      @receiver = receiver
      @chat = chat
      @reason = reason
      @bank = Bank.new(chat)
    end

    # asked: the signed number. Locks both rows, always in the same order, so
    # two members giving to each other at once don't deadlock.
    def call(asked)
      @bank.open
      User.transaction do
        User.where(id: [ @giver.id, @receiver.id ]).order(:id).lock.load
        asked.positive? ? give(asked) : take(-asked)
      end
    end

    private

    def give(asked)
      balance = @bank.balance(@giver)
      free = self.class.free_left(@giver, @bank)
      amount = [ asked, free + balance ].min
      record(amount, paid: [ amount - free, 0 ].max, balance: balance)
    end

    def take(asked)
      balance = @bank.balance(@giver)
      there = @bank.balance(@receiver)
      amount = [ asked, there, balance * 2 ].min
      record(-amount, paid: (amount / 2.0).ceil, balance: balance, nothing_to_take: there.zero?)
    end

    def record(amount, paid:, balance:, nothing_to_take: false)
      @receiver.points.create!(chat: @chat, giver: @giver, amount: amount, reason: @reason) unless amount.zero?
      @giver.points.create!(chat: @chat, amount: -paid, reason: amount.positive? ? "Подарунок" : "Плата за мінус") if paid.positive?
      Result.new(amount: amount, paid: paid, left: balance - paid, nothing_to_take: nothing_to_take)
    end
  end
end
