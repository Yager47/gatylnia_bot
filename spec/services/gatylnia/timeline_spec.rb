require "rails_helper"

RSpec.describe Gatylnia::Timeline do
  def event(user_id, *time, amount: 1)
    described_class::Event.new(user_id: user_id, at: Time.zone.local(2026, *time), amount: amount)
  end

  it "adds up amounts, ranks members and says when it started" do
    result = described_class.new([ event(2, 3, 1, 9), event(1, 2, 1, 9), event(1, 4, 1, 9, amount: 2) ]).to_h

    expect(result).to include(
      "since" => "2026-02-01",
      "total" => 4,
      "ranking" => [ { "user_id" => 1, "total" => 3 }, { "user_id" => 2, "total" => 1 } ]
    )
  end

  it "lists the top 3 days, a tie going to the day with more people, then the earlier" do
    result = described_class.new([
      event(1, 5, 1, 9), event(1, 5, 1, 12),
      event(1, 5, 2, 9), event(2, 5, 2, 9),
      event(1, 5, 4, 9), event(1, 5, 3, 9)
    ]).to_h

    expect(result["top_days"]).to eq([
      { "date" => "2026-05-02", "total" => 2, "people" => 2 },
      { "date" => "2026-05-01", "total" => 2, "people" => 1 },
      { "date" => "2026-05-03", "total" => 1, "people" => 1 }
    ])
  end

  it "finds the busiest month, weekday and hour in Kyiv time" do
    # 22:30 UTC on Sunday, May 31 is 01:30 on Monday, June 1 in Kyiv.
    late = described_class::Event.new(user_id: 1, at: Time.utc(2026, 5, 31, 22, 30), amount: 1)
    result = described_class.new([ late ]).to_h

    expect(result).to include(
      "busiest_month" => { "month" => 6, "total" => 1 },
      "busiest_weekday" => { "weekday" => 1, "total" => 1 },
      "busiest_hour" => { "hour" => 1, "total" => 1 }
    )
  end

  it "uses only timed events for when, and all of them for how many" do
    kept = event(1, 5, 1, 9)
    result = described_class.new([ kept, event(1, 6, 1, 9), event(1, 6, 1, 9) ], timed: [ kept ]).to_h

    expect(result["total"]).to eq(3)
    expect(result["top_days"].pluck("date")).to eq([ "2026-05-01" ])
    expect(result["busiest_month"]).to eq("month" => 5, "total" => 1)
  end

  it "gives the most one member did in a day" do
    timeline = described_class.new([ event(1, 5, 1, 9), event(2, 5, 1, 9), event(2, 5, 2, 9), event(2, 5, 2, 10) ])

    expect(timeline.record_day).to eq("user_id" => 2, "date" => "2026-05-02", "total" => 2)
  end

  it "is empty without events" do
    timeline = described_class.new([])

    expect(timeline.to_h).to eq(
      "since" => nil, "total" => 0, "ranking" => [], "top_days" => [],
      "busiest_month" => nil, "busiest_weekday" => nil, "busiest_hour" => nil
    )
    expect(timeline.record_day).to be_nil
  end
end
