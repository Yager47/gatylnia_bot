module Zhmykhcoins
  # Pays a chat's members for something they did, once per key, and takes it
  # back when it no longer holds. The key ("review-12", "achievement-40")
  # lives on the Point, so paying twice changes nothing.
  class Rewards
    # From NEW_RULES_FROM, where both Camerton and жмихкоїни are on.
    def self.on?(chat)
      Zhmykhcoins.new_rules? && chat.camerton_enabled? && !chat.quiet?
    end

    def initialize(chat)
      @chat = chat
      @bank = Bank.new(chat)
    end

    # Each returns how much the member's balance changed. A penalty (a
    # negative amount) takes no more than there is.
    def pay(user_id, key, amount, reason:)
      return 0 unless self.class.on?(@chat)

      with_user(user_id) do |user|
        point = user.points.find_or_initialize_by(chat: @chat, reward_key: key)
        amount = -@bank.loss(user, -amount) if amount.negative?
        next 0 if amount.zero? || amount == point.amount && point.persisted?

        change = amount - (point.persisted? ? point.amount : 0)
        point.update!(amount: amount, reason: reason)
        change
      end
    end

    # What's spent already can't be taken now, so it stays paid under the
    # same key: earning the reward again pays only the difference. Covering
    # the debt instead would let a review be paid, spent, removed and
    # written again for ever.
    def take_back(user_id, key)
      with_user(user_id) do |user|
        point = user.points.find_by(chat: @chat, reward_key: key)
        next 0 unless point

        change = -@bank.loss(user, point.amount)
        kept = point.amount + change
        kept.zero? ? point.destroy! : point.update!(amount: kept)
        change
      end
    end

    private

    def with_user(user_id)
      @bank.open
      user = User.find(user_id)
      user.with_lock { yield user }
    end
  end
end
