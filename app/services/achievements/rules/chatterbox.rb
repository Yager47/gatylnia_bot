module Achievements
  module Rules
    # Базікало: a review with a voice message or a video note among its
    # messages, counted all month.
    class Chatterbox < Tally
      def period_kind
        :month
      end

      def reviews(chat, period)
        spoken = ReviewMessage.where("review_messages.review_id = reviews.id")
          .where(source: %i[voice video_note])
        Reviews.first_sent_in(chat, period.range).where(spoken.arel.exists)
      end

      private

      def tail = "голосовим чи кружечком"
      def verb = "знову базікає"
      def icon = "🎙️"
    end
  end
end
