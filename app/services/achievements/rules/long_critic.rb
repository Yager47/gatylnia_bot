module Achievements
  module Rules
    # Розгорнутий критик: a review of at least LENGTH characters in all
    # (voice and video notes by their transcripts), counted all week.
    class LongCritic < Tally
      LENGTH = 200

      def period_kind
        :week
      end

      def reviews(chat, period)
        Reviews.first_sent_in(chat, period.range).where(<<~SQL.squish, LENGTH)
          (SELECT SUM(char_length(review_messages.text)) FROM review_messages
           WHERE review_messages.review_id = reviews.id) >= ?
        SQL
      end

      private

      def tail = "від #{LENGTH} символів"
      def verb = "знову розписує"
      def icon = "📝"
    end
  end
end
