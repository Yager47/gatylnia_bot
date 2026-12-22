module Zhmykhcoins
  # Жмихкоїни for Camerton shares and reviews from NEW_RULES_FROM on:
  # - sharing a release nobody shared in the chat before, once the bot has
  #   announced it: SHARE, the first SHARES_A_DAY of a member's Kyiv day;
  # - scoring a release someone else shared: REVIEW, the first
  #   REVIEWS_A_DAY of the day, by the review's first message.
  # Works out everything due and brings the Points in line with it, so it's
  # safe to run any time (CheckAchievementsJob): a removed review's reward
  # is taken back, and merged releases are paid for once.
  #
  # Reads every share and review since NEW_RULES_FROM: fine for a chat's few
  # thousand a year.
  class MusicRewards
    SHARE = { "song" => 10, "album" => 20 }.freeze
    REVIEW = { "song" => 20, "album" => 50 }.freeze
    SHARES_A_DAY = 3
    REVIEWS_A_DAY = 5

    Due = Data.define(:amount, :reason)

    def initialize(chat)
      @chat = chat
      @rewards = Rewards.new(chat)
    end

    # The chat row lock keeps two runs from paying the same thing at once.
    def sync
      return unless Rewards.on?(@chat)

      @chat.with_lock do
        due = shares.merge(reviews)
        paid = paid_amounts

        due.each do |(user_id, key), reward|
          @rewards.pay(user_id, key, reward.amount, reason: reward.reason) unless paid[[ user_id, key ]] == reward.amount
        end
        (paid.keys - due.keys).each { |user_id, key| @rewards.take_back(user_id, key) }
      end
    end

    private

    # { [user_id, key] => amount }
    def paid_amounts
      points = Point.where(chat: @chat)
      points.where("reward_key LIKE 'share-%'").or(points.where("reward_key LIKE 'review-%'"))
        .pluck(:user_id, :reward_key, :amount).to_h { |user_id, key, amount| [ [ user_id, key ], amount ] }
    end

    def shares
      firsts = ReleaseShare.where(chat: @chat).select("DISTINCT ON (release_id) id").order(:release_id, :shared_at, :id)
      rows = ReleaseShare.where(id: firsts, shared_at: NEW_RULES_FROM..).where.not(announced_at: nil)
        .joins(:release).order(:shared_at, :id)
        .pluck(:user_id, :release_id, "releases.kind", :shared_at)
      due(rows, "share", SHARE, SHARES_A_DAY, "Поширення")
    end

    def reviews
      rows = Achievements::Reviews.first_sent_in(@chat, NEW_RULES_FROM..)
        .where(Achievements::Reviews::NOT_OWN_SHARE)
        .joins(:release).order("firsts.first_at", "reviews.id")
        .pluck(:user_id, :release_id, "releases.kind", "firsts.first_at")
      due(rows, "review", REVIEW, REVIEWS_A_DAY, "Відгук")
    end

    # rows: [user_id, release_id, kind, time], oldest first.
    def due(rows, name, amounts, a_day, reason)
      rows.group_by { |user_id, _release_id, _kind, at| [ user_id, at.in_time_zone.to_date ] }.values
        .flat_map { |day| day.first(a_day) }
        .to_h { |user_id, release_id, kind, _at| [ [ user_id, "#{name}-#{release_id}" ], Due.new(amount: amounts.fetch(kind), reason: reason) ] }
    end
  end
end
