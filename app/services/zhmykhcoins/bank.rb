module Zhmykhcoins
  # Whose жмихкоїни are whose. Until NEW_RULES_FROM each chat is its own
  # bank, with everything ever given in it. From then on:
  # - only жмихкоїни from NEW_RULES_FROM count (the older Points stay, for
  #   the stats), and everyone opens with OPENING, Гатун року with
  #   WINNER_OPENING;
  # - the chats in ZHMYKHCOINS_BANK_CHAT_IDS (Telegram chat ids, separated by
  #   commas) share one bank: one balance per member over all of them;
  # - a balance never goes below zero.
  # A Point still belongs to the chat it happened in.
  class Bank
    OPENING = 1000
    WINNER_OPENING = 2000
    OPENING_REASON = "Стартові жмихкоїни".freeze

    attr_reader :chats

    # The chats that share a bank with chat from NEW_RULES_FROM, itself
    # included, in the variable's order: the first one gets the weekly summary.
    def self.sharing_with(chat)
      ids = ENV["ZHMYKHCOINS_BANK_CHAT_IDS"].to_s.split(",").map(&:strip)
      return [ chat ] unless ids.include?(chat.telegram_id)

      Chat.where(telegram_id: ids).sort_by { |other| ids.index(other.telegram_id) }
    end

    def initialize(chat)
      @chat = chat
      @new_rules = Zhmykhcoins.new_rules?
      @chats = @new_rules ? self.class.sharing_with(chat) : [ chat ]
    end

    # Everything the balances are made of.
    def points
      points = Point.where(chat: chats)
      @new_rules ? points.where(created_at: NEW_RULES_FROM..) : points
    end

    # The points members got or lost by doing something.
    def earned
      points.where("points.reason IS DISTINCT FROM ?", OPENING_REASON)
    end

    def balance(user)
      open
      points.where(user: user).sum(:amount)
    end

    # user_id => balance; members without points are left out.
    def balances
      open
      points.group(:user_id).sum(:amount)
    end

    # Takes fee and returns the Point, or nil when the balance doesn't cover
    # it. Locks the user's row so two purchases at once can't both pass the
    # check.
    def spend(user, fee, reason:)
      open
      user.with_lock do
        next if balance(user) < fee

        user.points.create!(chat: @chat, amount: -fee, reason: reason)
      end
    end

    # How much of a loss the balance can take: all of it under the old rules.
    # Call with the user's row locked.
    def loss(user, amount)
      @new_rules ? [ amount, balance(user) ].min : amount
    end

    # Brings a balance back up to zero, for when жмихкоїни already spent are
    # taken back (a removed coffee's reward).
    def cover_debt(user)
      return unless @new_rules

      user.with_lock do
        debt = -balance(user)
        user.points.create!(chat: @chat, amount: debt, reason: "Нижче нуля не буває") if debt.positive?
      end
    end

    # Gives the members who don't have them yet their opening жмихкоїни. Runs
    # on first use rather than from a job at midnight, which a restart could
    # skip; members who join later open the same way. The lock on the bank's
    # first chat keeps two updates at once from both giving them.
    def open
      return if !@new_rules || unopened.empty?

      Chat.transaction do
        Chat.lock.find(chats.map(&:id).min)
        winners = winner_ids
        unopened.each do |user_id|
          amount = winners.include?(user_id) ? WINNER_OPENING : OPENING
          Point.create!(chat: chats.first, user_id: user_id, amount: amount, reason: OPENING_REASON)
        end
      end
    end

    private

    def unopened
      opened = points.where(reason: OPENING_REASON).select(:user_id)
      ChatUser.where(chat: chats).joins(:user).merge(User.not_ignored).where.not(user_id: opened).distinct.pluck(:user_id)
    end

    # Гатун року as the year recap announced it, or by the entries when the
    # recap wasn't posted.
    def winner_ids
      year = NEW_RULES_FROM.year - 1
      announced = YearRecap.where(chat: chats, year: year).filter_map { |recap| recap.data["winner_ids"] }
      return announced.flatten if announced.any?

      counts = Entry.where(chat: chats, created_at: Time.zone.local(year).all_year).group(:user_id).count
      counts.select { |_user_id, count| count == counts.values.max }.keys
    end
  end
end
