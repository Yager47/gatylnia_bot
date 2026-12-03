module Achievements
  module Rules
    # Блискавка: scoring a release someone else shared within an hour of the
    # share, counted all week.
    class Lightning < Tally
      def period_kind
        :week
      end

      def reviews(chat, period)
        Reviews.first_sent_in(chat, period.range)
          .joins(Reviews::FIRST_SHARE).where(Reviews::NOT_OWN_SHARE)
          .where("firsts.first_at <= first_shares.shared_at + interval '1 hour'")
      end

      private

      def tail = "протягом години після посилання"
      def verb = "знову блискає"
      def icon = "⚡"
    end
  end
end
