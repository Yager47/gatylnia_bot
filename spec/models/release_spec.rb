require "rails_helper"

RSpec.describe Release do
  it "is unique per platform and external id at the database level" do
    create(:release, external_id: "lYBUbBu4W08")

    expect { described_class.new(platform: "youtube_music", external_id: "lYBUbBu4W08", kind: :song, url: "x").save!(validate: false) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "can't be deleted while it has shares" do
    share = create(:release_share)

    expect { share.release.destroy }.to raise_error(ActiveRecord::DeleteRestrictionError)
  end

  describe ".with_genre" do
    it "matches a substring of a genre or style in any case, and never releases without them" do
      rock = create(:release, genres: [ "Rock" ], styles: [ "Post-Punk" ])
      post_rock = create(:release, genres: [ "Electronic" ], styles: [ "Post-Rock" ])
      styles_only = create(:release, genres: nil, styles: [ "Punk Rock" ])
      jazz = create(:release, genres: [ "Jazz" ], styles: [])
      create(:release, genres: nil, styles: nil)

      expect(described_class.with_genre("rock")).to contain_exactly(rock, post_rock, styles_only)
      expect(described_class.with_genre("POST-PUNK")).to contain_exactly(rock)
      expect(described_class.with_genre("jazz")).to contain_exactly(jazz)
    end

    it "treats LIKE wildcards in the text literally" do
      create(:release, genres: [ "Rock" ])

      expect(described_class.with_genre("%")).to be_empty
      expect(described_class.with_genre("r_ck")).to be_empty
    end
  end

  describe ".matching" do
    it "keeps a kind, a genre, style or artist containing the text, both, or everything" do
      rock_album = create(:release, :album, artist: "Idles", genres: [ "Rock" ])
      rock_song = create(:release, :song, artist: "Idles", styles: [ "Punk Rock" ])
      coltrane = create(:release, :album, artist: "John Coltrane", genres: [ "Jazz" ])

      expect(described_class.matching).to contain_exactly(rock_album, rock_song, coltrane)
      expect(described_class.matching(kind: "album")).to contain_exactly(rock_album, coltrane)
      expect(described_class.matching(query: "rock")).to contain_exactly(rock_album, rock_song)
      expect(described_class.matching(query: "COLTRANE")).to contain_exactly(coltrane)
      expect(described_class.matching(kind: "song", query: "rock")).to contain_exactly(rock_song)
      expect(described_class.matching(kind: "song", query: "jazz")).to be_empty
    end
  end
end
