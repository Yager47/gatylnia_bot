module Achievements
  module Rules
    # Археолог: scoring a release someone else shared more than DAYS days
    # earlier (after the daily reminder gave up on it), counted all week.
    # Shares from a history import don't count: they were never announced,
    # so nobody in the chat saw them go unanswered.
    class Archaeologist < Tally
      DAYS = 7
      NOUNS = [ "оцінка давнього релізу", "оцінки давніх релізів", "оцінок давніх релізів" ].freeze

      def period_kind
        :week
      end

      def reviews(chat, period)
        Reviews.first_sent_in(chat, period.range)
          .joins(Reviews::FIRST_SHARE).where(Reviews::NOT_OWN_SHARE)
          .where("first_shares.announced_at IS NOT NULL")
          .where("firsts.first_at >= first_shares.shared_at + make_interval(days => ?)", DAYS)
      end

      private

      def tail = "(понад #{DAYS} днів після посилання)"
      def verb = "знову копає"
      def icon = "🏺"
    end
  end
end
