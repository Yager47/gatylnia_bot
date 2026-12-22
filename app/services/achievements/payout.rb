module Achievements
  # The жмихкоїни achievements bring, where the chat has them
  # (Zhmykhcoins::Rewards). Each is paid once per period and taken back with
  # the achievement; Серія pays at its milestones. Every method returns how
  # much the member's balance changed.
  class Payout
    AMOUNTS = {
      "song_marathon" => 150,
      "eater" => 100,
      "song_half_marathon" => 75, "genre_tourist" => 75, "album_eater" => 75, "best_sharer" => 75,
      "first_listener" => 50, "rescuer" => 50, "bubble_exit" => 50, "necromancer" => 50,
      "song_eater" => 50, "grumbler" => 50, "contrarian" => 50,
      "split" => 40,
      "long_critic" => 30, "all_positive" => 30,
      "lightning" => 20, "archaeologist" => 20, "chatterbox" => 20,
      "unanimous" => 10,
      # Anyone could earn it by changing their own scores.
      "turncoat" => 0,
      "worst_sharer" => -25
    }.freeze
    # Серія: days in a row => жмихкоїни; STREAK_LATER at each later milestone.
    STREAK = { 3 => 30, 7 => 75, 10 => 100 }.freeze
    STREAK_LATER = 50

    # " (+50 жмихкоїнів)" for an announcement; empty when nothing changed.
    def self.note(change)
      change.zero? ? "" : " (#{Zhmykhcoins.count(change, signed: true)})"
    end

    def initialize(chat)
      @rewards = Zhmykhcoins::Rewards.new(chat)
    end

    def award(rule, achievement)
      @rewards.pay(achievement.user_id, key(achievement), AMOUNTS.fetch(rule.code, 0), reason: "Ачівка: #{rule.title}")
    end

    def take_back(achievement)
      @rewards.take_back(achievement.user_id, key(achievement))
    end

    # The run went from `from` to `to` days: pays the milestones it passed,
    # or takes back the ones it fell under.
    def streak(rule, achievement, from:, to:)
      milestones = ([ from, to ].min + 1..[ from, to ].max).select { |day| rule.milestone?(day) }
      milestones.sum do |day|
        day_key = "#{key(achievement)}-#{day}"
        if to > from
          @rewards.pay(achievement.user_id, day_key, STREAK.fetch(day, STREAK_LATER), reason: "Ачівка: #{rule.title}, день #{day}")
        else
          @rewards.take_back(achievement.user_id, day_key)
        end
      end
    end

    private

    def key(achievement)
      "achievement-#{achievement.id}"
    end
  end
end
