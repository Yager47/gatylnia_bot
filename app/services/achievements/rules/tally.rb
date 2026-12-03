module Achievements
  module Rules
    # An achievement for every review of some kind dated this week or
    # month: the first one earns it, each further one is announced with the
    # period's count ("📝 @olya знову розписує: 3 оцінки від 200 символів
    # цього тижня"), and losing them all takes it back. Subclasses define
    # period_kind, reviews(chat, period), and the wording: NOUNS (the three
    # plural forms), tail, verb and icon.
    class Tally < Rule
      NOUNS = %w[оцінка оцінки оцінок].freeze
      THIS_PERIOD = { week: "цього тижня", month: "цього місяця" }.freeze

      attr_reader :code, :title

      def initialize(code:, title:)
        @code = code
        @title = title
      end

      def description
        "#{self.class::NOUNS.first} #{tail} #{this_period}"
      end

      # One query however many members.
      def levels(chat, period)
        reviews(chat, period).group(:user_id).count
      end

      def winner_ids(chat, period)
        levels(chat, period).keys
      end

      def line(change, mention, level, period_key: nil)
        return "↩️ #{mention} втрачає ачівку «#{title}»: #{self.class::NOUNS.last} #{tail} #{this_period} не лишилось" if change == :revoked

        super
      end

      private

      def level_line(mention, level)
        "#{icon} #{mention} #{verb}: #{Plural.count(level, *self.class::NOUNS)} #{tail} #{this_period}"
      end

      def this_period
        THIS_PERIOD.fetch(period_kind)
      end
    end
  end
end
