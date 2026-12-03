module Achievements
  module Rules
    # Розгорнутий критик: a review of at least LENGTH characters in all
    # (voice and video notes by their transcripts), dated this week. The
    # first one earns it; every further one is announced with the week's
    # count, and losing them all takes it back.
    class LongCritic < Rule
      LENGTH = 200

      attr_reader :code, :title

      def initialize(code:, title:)
        @code = code
        @title = title
      end

      def period_kind
        :week
      end

      def description
        "оцінка від #{LENGTH} символів цього тижня"
      end

      def levels(chat, period)
        Reviews.first_sent_in(chat, period.range)
          .where(<<~SQL.squish, LENGTH)
            (SELECT SUM(char_length(review_messages.text)) FROM review_messages
             WHERE review_messages.review_id = reviews.id) >= ?
          SQL
          .group(:user_id).count
      end

      def winner_ids(chat, period)
        levels(chat, period).keys
      end

      def line(change, mention, level, period_key: nil)
        return "↩️ #{mention} втрачає ачівку «#{title}»: оцінок від #{LENGTH} символів цього тижня не лишилось" if change == :revoked

        super
      end

      private

      # "📝 @olya знову розписує: 3 оцінки від 200 символів цього тижня"
      def level_line(mention, level)
        "📝 #{mention} знову розписує: #{Plural.count(level, 'оцінка', 'оцінки', 'оцінок')} від #{LENGTH} символів цього тижня"
      end
    end
  end
end
