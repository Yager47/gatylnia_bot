require "rails_helper"

RSpec.describe Camerton::DiscogsBackfill do
  let(:discogs) { instance_double(Camerton::Discogs, requests_per_minute: 25) }
  let(:pauses) { [] }
  let(:output) { StringIO.new }

  def backfill(recheck_unmatched: false)
    described_class.new(discogs: discogs, recheck_unmatched: recheck_unmatched, sleeper: ->(seconds) { pauses << seconds }, output: output).call
  end

  def discogs_finds(genres:, styles:)
    allow(discogs).to receive_messages(
      search_masters: [ { "id" => 7, "year" => "1975", "format" => [ "Album" ] } ],
      master: { "id" => 7, "title" => "A Night At The Opera", "year" => 1975, "genres" => genres, "styles" => styles }
    )
  end

  it "looks up only resolved, unmerged releases never checked" do
    discogs_finds(genres: [ "Rock" ], styles: [ "Art Rock" ])
    unchecked = create(:release, :resolved)
    checked = create(:release, :resolved, discogs_checked_at: 1.day.ago)
    merged = create(:release, :resolved, merged_into: unchecked)
    pending = create(:release)

    report = backfill

    expect(report).to have_attributes(matched: 1, unmatched: 0, failed: 0)
    expect(unchecked.reload).to have_attributes(genres: [ "Rock" ], styles: [ "Art Rock" ], year: 1975)
    expect([ checked, merged, pending ].map { |release| release.reload.genres }).to all(be_nil)
    expect(output.string).to include("#{unchecked.id} 🎵 Queen — Bohemian Rhapsody: Rock, Art Rock")
  end

  it "with recheck_unmatched also asks again about releases checked with no match" do
    discogs_finds(genres: [ "Rock" ], styles: [])
    unchecked = create(:release, :resolved)
    unmatched = create(:release, :resolved, discogs_checked_at: 1.day.ago)
    matched = create(:release, :resolved, discogs_checked_at: 1.day.ago, discogs_master_id: 3, genres: [ "Jazz" ])

    expect(described_class.releases(recheck_unmatched: true)).to contain_exactly(unchecked, unmatched)
    expect(backfill(recheck_unmatched: true)).to have_attributes(matched: 2, unmatched: 0, failed: 0)
    expect([ unchecked, unmatched ].map { |release| release.reload.genres }).to all(eq([ "Rock" ]))
    expect(matched.reload.genres).to eq([ "Jazz" ])
  end

  it "counts a failed recheck as failed and keeps its old check time" do
    allow(discogs).to receive(:search_masters).and_raise(Camerton::Discogs::TransientError, "Discogs answered 429")
    allow(Rails.logger).to receive(:warn)
    release = create(:release, :resolved, discogs_checked_at: Time.zone.local(2026, 10, 1))

    expect(backfill(recheck_unmatched: true)).to have_attributes(matched: 0, unmatched: 0, failed: 1)
    expect(release.reload.discogs_checked_at).to eq(Time.zone.local(2026, 10, 1))
  end

  it "pauses after each release to stay under the rate limit" do
    discogs_finds(genres: [ "Rock" ], styles: [])
    create_list(:release, 2, :resolved)

    backfill

    expect(pauses).to eq([ 9.6, 9.6 ])
  end

  it "counts a release Discogs doesn't know as checked" do
    allow(discogs).to receive(:search_masters).and_return([])
    release = create(:release, :resolved)

    expect(backfill).to have_attributes(matched: 0, unmatched: 1, failed: 0)
    expect(release.reload.discogs_checked_at).to be_present
  end

  it "leaves a failed release for the next run and waits a full minute" do
    allow(discogs).to receive(:search_masters).and_raise(Camerton::Discogs::TransientError, "Discogs answered 429")
    allow(Rails.logger).to receive(:warn)
    release = create(:release, :resolved)

    expect(backfill).to have_attributes(matched: 0, unmatched: 0, failed: 1)
    expect(release.reload.discogs_checked_at).to be_nil
    expect(described_class.releases).to include(release)
    expect(pauses).to eq([ 60 ])
  end
end
