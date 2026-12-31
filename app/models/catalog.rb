# ----------------------------------------------------------
# Gallery: A Photographer's gallery/portfolio tool
# Copyright (c) 2023 David S Anderson, All Rights Reserved
# ----------------------------------------------------------

class Catalog < ApplicationRecord
  include GangTaggable
  include GangLocatable

# ------------------------------------------------------------------------------
  belongs_to :talent, optional: true
  has_many :photos, dependent: :destroy

  validates :name, presence: true
  validates :fname, presence: true, uniqueness: true
  validates_presence_of  :fpath

  before_validation :set_default_name
  serialize :display_filter, coder: Gallery::CurationCriteria

# ------------------------------------------------------------------------------

  def display_filter_active?
    display_filter.present? && display_filter.active?
  end

  def filtered_photos
    return photos unless display_filter_active?

    PhotoQuery.new(display_filter, photos).resolve
  end

  def assigned_categories
    tag_ids = Tag.joins(:photos)
                 .where(photos: { catalog_id: id })
                 .distinct
                 .select(:id)

    Category.includes(:tags)
            .where(tags: { id: tag_ids })
            .order("categories.name ASC, tags.name ASC")
  end

  def curated?
    photo_ids = photos.select(:id)
    PortfolioItem.where(photo_id: photo_ids).exists? ||
      ExhibitionItem.where(photo_id: photo_ids).exists?
  end

  def curated_portfolios
    Portfolio.joins(:portfolio_items)
             .where(portfolio_items: { photo_id: photos.select(:id) })
             .distinct
             .order(:title)
  end

  def curated_exhibitions
    Exhibition.joins(:exhibition_items)
              .where(exhibition_items: { photo_id: photos.select(:id) })
              .distinct
              .order(:title)
  end

# ------------------------------------------------------------------------------
  def self.dashboard_metrics
    available_disk_count = begin
      # Uses CatalogHelper logic or inspects source directory
      picpath = File.join(Rails.configuration.photo_path, Rails.configuration.photo_base)
      picglob = File.join(picpath, "**", Rails.configuration.photo_source)
      Dir[picglob].size
    rescue
      0
    end

    {
      ingested_count: count,
      available_disk_count: available_disk_count,
      indexed_photos_count: Photo.active_candidates.count
    }
  end

# ------------------------------------------------------------------------------
  private

  def set_default_name
    self.name = File.basename(fname.to_s) if name.blank? && fname.present?
  end
# ------------------------------------------------------------------------------
#
end  # class
