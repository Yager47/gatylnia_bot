class Release < ApplicationRecord
  has_many :shares, class_name: "ReleaseShare", dependent: :restrict_with_exception
  has_many :reviews, dependent: :restrict_with_exception
  has_many :skips, class_name: "ReleaseSkip", dependent: :restrict_with_exception
  has_many :guess_games, dependent: :restrict_with_exception

  # Set when another link turned out to be the same song or album
  # (Camerton::ReleaseMerge): this row then only maps its link to that one.
  belongs_to :merged_into, class_name: "Release", optional: true

  enum :kind, { song: 0, album: 1 }, validate: true

  # unresolvable: the platform has no metadata for it (deleted, private, or
  # not embeddable). It can still be shared and reviewed.
  enum :status, { pending: 0, resolved: 1, unresolvable: 2 }, validate: true

  # No uniqueness validation: the unique index on [platform, external_id]
  # enforces it, and creation goes through create_or_find_by!.
  validates :platform, :external_id, :url, presence: true

  # Releases with a Discogs genre or style containing the text, in any case:
  # "rock" matches Rock, Post-Rock and Punk Rock. Releases Discogs didn't
  # match have neither, so they never match.
  scope :with_genre, ->(text) {
    pattern = "%#{sanitize_sql_like(text)}%"
    where("EXISTS (SELECT 1 FROM unnest(releases.genres || releases.styles) AS tag WHERE tag ILIKE ?)", pattern)
  }

  # Releases whose artist contains the text, in any case: "coltrane" matches
  # John Coltrane and "John Coltrane & Johnny Hartman". A leading-wildcard
  # ILIKE can't use a btree index; fine at hundreds of releases, a pg_trgm
  # GIN index is the fix if it ever isn't.
  scope :with_artist, ->(text) { where("releases.artist ILIKE ?", "%#{sanitize_sql_like(text)}%") }

  # The filter of "що послухати" and "що переслухати": only albums or songs
  # (kind: "album" or "song", nil for both) and only releases whose genre,
  # style or artist contains the text (query, nil for any).
  def self.matching(kind: nil, query: nil)
    releases = all
    releases = releases.where(kind: kind) if kind
    releases = releases.merge(with_genre(query).or(with_artist(query))) if query
    releases
  end

  # The release a Camerton::Link points to, created pending if new. Safe when
  # two jobs see the same new link at once (create_or_find_by!).
  def self.find_or_create_for(link)
    release = find_by(platform: link.platform, external_id: link.external_id) ||
      create_or_find_by!(platform: link.platform, external_id: link.external_id) do |new_release|
        new_release.kind = link.kind
        new_release.url = link.url
      end

    release.canonical
  end

  # The release a Camerton::Link points to, or nil if it was never shared.
  def self.find_for(link)
    find_by(platform: link.platform, external_id: link.external_id)&.canonical
  end

  # The release shares and reviews are kept under: the one this was merged
  # into, or itself. Merges never chain, so one step is enough.
  def canonical
    merged_into || self
  end
end
