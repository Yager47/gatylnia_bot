module Gatylnia
  # When and by whom something was done over a period, for the year recap:
  # the total, the members' ranking, and the busiest days, month, weekday and
  # hour (Kyiv time). Works on events already loaded, so it runs no queries.
  class Timeline
    Event = Data.define(:user_id, :at, :amount) do
      def day
        at.in_time_zone.to_date
      end
    end

    TOP_DAYS = 3

    # timed: the events whose time can be trusted, used for everything about
    # when; the total and the ranking always count all events.
    def initialize(events, timed: events)
      @events = events
      @timed = timed
    end

    # Plain JSON. "since" is the day of the first event: coffee, say, has
    # only been tracked since October. Weekdays go from 1 (Monday) to 7.
    def to_h
      {
        "since" => @events.map(&:at).min&.then { |at| at.in_time_zone.to_date.iso8601 },
        "total" => @events.sum(&:amount),
        "ranking" => ranking,
        "top_days" => top_days,
        "busiest_month" => busiest("month") { |event| event.day.month },
        "busiest_weekday" => busiest("weekday") { |event| event.day.cwday },
        "busiest_hour" => busiest("hour") { |event| event.at.in_time_zone.hour }
      }
    end

    # The most one member did in a day, the earliest day on a tie.
    def record_day
      (user_id, day), total = sums { |event| [ event.user_id, event.day ] }
        .min_by { |(user_id, day), total| [ -total, day, user_id ] }
      { "user_id" => user_id, "date" => day.iso8601, "total" => total } if user_id
    end

    private

    def ranking
      @events.group_by(&:user_id).map { |user_id, own| { "user_id" => user_id, "total" => own.sum(&:amount) } }
        .sort_by { |row| [ -row["total"], row["user_id"] ] }
    end

    # Ties go to the day more members took part in, then to the earlier one.
    def top_days
      @timed.group_by(&:day)
        .map { |day, events| { "date" => day.iso8601, "total" => events.sum(&:amount), "people" => events.map(&:user_id).uniq.size } }
        .min_by(TOP_DAYS) { |row| [ -row["total"], -row["people"], row["date"] ] }
    end

    # The earlier month, weekday or hour on a tie.
    def busiest(unit, &)
      value, total = sums(&).min_by { |value, total| [ -total, value ] }
      { unit => value, "total" => total } if value
    end

    def sums(&)
      @timed.group_by(&).transform_values { |events| events.sum(&:amount) }
    end
  end
end
