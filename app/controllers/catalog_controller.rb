# ----------------------------------------------------------
# Gallery: A Photographer's gallery/portfolio tool
# Copyright (c) 2024 David S Anderson, All Rights Reserved
# ----------------------------------------------------------

class CatalogController < ApplicationController
  include CatalogHelper
  include CollectionGangTaggable

  before_action :validate_catalog, only: [:show, :assign_tag, :lookup_location, :assign_location, :refresh, :filter, :clear_filter]
 
# ----------------------------------------------------------
  # GALLERY_PATH, GALLERY_BASE, GALLERY_SOURCE
  # Rails.configuration.photo_path  -- string for basic path to photos: ex $HOME
  # Rails.configuration.photo_base  -- string for photos catalog: ex Pictures
  # Rails.configuration.photo_source  -- string for subdirectories containing photos for sourcing: ex darktable_exported
# ----------------------------------------------------------
# index -- show all loaded catalogs; allow user to select one
# ----------------------------------------------------------
  def index
    @list = Catalog.all
  end

# ----------------------------------------------------------
# show  -- show thumbnail pics of all photos in selected catalog
# ----------------------------------------------------------
  def show
    initialize_gang_location_state
    load_display_filter_state
  end

# ----------------------------------------------------------
# lookup_location  -- queries MTAANI from a geotagged catalog photo for review
# ----------------------------------------------------------
  def lookup_location
    initialize_gang_location_state
    source_photo = resolve_lookup_photo

    if source_photo.nil?
      @lookup_alert = "No geotagged photos available in catalog for MTAANI lookup."
    else
      apply_mtaani_lookup(source_photo)
    end

    respond_to_location_lookup
  end

# ----------------------------------------------------------
# assign_location  -- gang-assigns location fields across catalog photos
# ----------------------------------------------------------
  def assign_location
    location_info    = ::Gallery::Environ::LocationInfo.from_params(params)
    overwrite_blanks = ActiveModel::Type::Boolean.new.cast(params[:overwrite_blanks])

    if location_info.blank? && !overwrite_blanks
      redirect_to @catalog, alert: "Enter or look up at least one location field to assign."
      return
    end

    result = @catalog.gang_assign_location!(location_info, overwrite_blanks: overwrite_blanks)
    redirect_to @catalog, notice: format_gang_location_notice(result)
  end

# ----------------------------------------------------------
# selectcatalog  -- show all non-loaded pic catalogs; allow user to select one
# ----------------------------------------------------------
  def selectcatalog
    catalogs = Catalog.all
    @catalog_list = catalogs.map(&:fname)
    available = (picture_source_catalogs - @catalog_list).sort

    # Group by top-level bucket (e.g. "DarkFire Photography", "pix", etc.)
    @grouped_catalogs = available.group_by do |path|
      parts = path.split(File::SEPARATOR)
      parts.size > 1 ? parts.first : "(Root)"
    end
  end
# ----------------------------------------------------------
# loadphotos  -- loads into db all photos from the selected catalog
# ----------------------------------------------------------
  def loadphotos
    @my_catalog = params[:catalog]
    custom_name = params[:name].presence

    if @my_catalog.blank?
      flash[:alert] = "No catalog folder selected."
      flash[:show_flash] = true
      redirect_to catalog_index_path and return
    end

    dirpath, dotfile_warning = resolve_catalog_dirpath(@my_catalog)

    # Policy A: Directory must exist and contain at least one JPEG
    unless Dir.exist?(dirpath)
      abort_msg = "Ingestion aborted: Directory '#{dirpath}' does not exist."
      flash[:alert] = [dotfile_warning, abort_msg].compact.join(" ")
      flash[:show_flash] = true
      redirect_to catalog_index_path and return
    end

    photo_files = Dir.glob(File.join(dirpath, "*.{jpg,JPG,jpeg,JPEG}"))
    if photo_files.empty?
      abort_msg = "Ingestion aborted: No JPEG images found in '#{@my_catalog}'."
      flash[:alert] = [dotfile_warning, abort_msg].compact.join(" ")
      flash[:show_flash] = true
      redirect_to catalog_index_path and return
    end

    # Persist catalog record only after verifying valid image set
    catalog = Catalog.find_or_create_by!(fname: @my_catalog) do |c|
      c.fpath = dirpath
      c.name  = custom_name if custom_name.present?
    end
    catalog.update!(fpath: dirpath) if catalog.fpath != dirpath

    # Update session state hook
    gallery_state.current_catalog_id = catalog.id

    ingested_count = ingest_photos_into(catalog, photo_files, dirpath)

    flash[:alert]  = "#{dotfile_warning} " if dotfile_warning.present?
    flash[:notice] = "Ingested catalog '#{catalog.name}' (#{ingested_count} photos loaded)."
    flash[:show_flash] = true
    redirect_to catalog_index_path
  end

# ----------------------------------------------------------
# refresh  -- scans catalog source directory and ingests any new JPEGs
# ----------------------------------------------------------
  def refresh
    dirpath, dotfile_warning = resolve_catalog_dirpath(@catalog.fname)

    unless Dir.exist?(dirpath)
      abort_msg = "Refresh aborted: directory not found."
      flash[:alert] = [dotfile_warning, abort_msg].compact.join(" ")
      flash[:show_flash] = true
      redirect_to catalog_path(@catalog) and return
    end

    @catalog.update!(fpath: dirpath) if @catalog.fpath != dirpath

    photo_files    = Dir.glob(File.join(dirpath, "*.{jpg,JPG,jpeg,JPEG}"))
    ingested_count = ingest_photos_into(@catalog, photo_files, dirpath)

    flash[:alert]  = dotfile_warning if dotfile_warning.present?
    flash[:notice] = ingested_count.positive? ? "#{ingested_count} added." : "No new photos."
    flash[:show_flash] = true
    redirect_to catalog_path(@catalog)
  end

# ----------------------------------------------------------
# filter  -- persists star/tag display filter on catalog
# ----------------------------------------------------------
  def filter
    criteria = ::Gallery::CurationCriteria.new(display_filter_params)
    @catalog.update!(display_filter: (criteria.active? ? criteria : nil))

    flash[:notice]     = criteria.active? ? "Display filter applied." : "Display filter cleared."
    flash[:show_flash] = true
    redirect_to catalog_path(@catalog)
  end

# ----------------------------------------------------------
# clear_filter  -- clears persisted display filter on catalog
# ----------------------------------------------------------
  def clear_filter
    @catalog.update!(display_filter: nil)

    flash[:notice]     = "Display filter cleared."
    flash[:show_flash] = true
    redirect_to catalog_path(@catalog)
  end
# ----------------------------------------------------------
# update  -- rechecks a catalog for any recent unload pics & loads them
# ----------------------------------------------------------

def update
    @catalog = Catalog.find(params[:id])

    if @catalog.update(catalog_params)
      flash[:notice] = if @catalog.talent_id.present?
                         "Assigned talent '#{@catalog.talent.talent_name}' to catalog '#{@catalog.name}'."
                       else
                         "Removed talent assignment from catalog '#{@catalog.name}'."
                       end
      flash[:show_flash] = true
      redirect_to catalog_index_path
    else
      flash[:alert] = "Failed to update catalog: #{@catalog.errors.full_messages.join(', ')}"
      flash[:show_flash] = true
      redirect_to catalog_index_path
    end
  end

# ----------------------------------------------------------
# destroy  -- destorys a catalog (from db) and all its related pics
#             guarded: aborts if any photo belongs to a portfolio or exhibition
# ----------------------------------------------------------
  def destroy
    @catalog = Catalog.find(params[:id])

    if @catalog.curated?
      refs = (@catalog.curated_portfolios.pluck(:title) + @catalog.curated_exhibitions.pluck(:title)).join(", ")
      flash[:alert] = "Cannot delete catalog '#{@catalog.name}': photos are curated in #{refs}."
      flash[:show_flash] = true
      redirect_to catalog_index_path and return
    end

    catalog_name = @catalog.name
    catalog_id   = @catalog.id

    ActiveRecord::Base.transaction do
      Talent.where(cover_id: @catalog.photos.select(:id)).update_all(cover_id: nil)
      @catalog.destroy!
    end

    gallery_state.current_catalog_id = nil if gallery_state.current_catalog_id == catalog_id

    flash[:notice] = "Deleted catalog '#{catalog_name}' and its photos."
    flash[:show_flash] = true
    redirect_to catalog_index_path
  rescue ActiveRecord::RecordNotFound
    flash[:alert] = "Catalog not found."
    flash[:show_flash] = true
    redirect_to catalog_index_path
  end


# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------
  def validate_catalog()
    @catalog = Catalog.find(params[:id])
    gallery_state.current_catalog_id = @catalog.id
    true     # returning true continues controller action
    
  rescue ActiveRecord::RecordNotFound
    puts "SHOW: ERROR NOT FOUND"
      flash[:notice] = "catalog doesn't exist"
      flash[:show_flash] = true
      # redirect_back
      false
  end

# ------------------------------------------------------------------------------

  private

  def catalog_params
    params.require(:catalog).permit(:name, :talent_id)
  end

  def display_filter_params
    params.fetch(:display_filter, {}).permit(:min_stars, tag_ids: [])
  end

  def load_display_filter_state
    @display_filter    = @catalog.display_filter_active? ? @catalog.display_filter : ::Gallery::CurationCriteria.new
    @displayed_photos  = @catalog.filtered_photos
    @total_count       = @catalog.photos.size
    @filtered_count    = @displayed_photos.size
    @filter_categories = @catalog.assigned_categories
  end

  def ingest_photos_into(catalog, photo_files, dirpath)
    existing_fns = catalog.photos.pluck(:filename).to_set
    candidates = photo_files.filter_map do |photofile|
      target_fn = filepath_to_fn(photofile)
      next if existing_fns.include?(target_fn)

      [photofile, target_fn]
    end
    return 0 if candidates.empty?

    meta_all = Exiftool.new(candidates.map(&:first))

    candidates.each do |photofile, target_fn|
      meta = meta_all.result_for(photofile).to_hash
      catalog.photos.create!(
        photo_dsc: fn_to_dsc(photofile, dirpath),
        filename:  target_fn,
        photodate: parse_photo_date(meta[:create_date], photofile),
        latitude:  meta[:gps_latitude],
        longitude: meta[:gps_longitude],
        width:     meta[:image_width],
        height:    meta[:image_height]
      )
    end

    candidates.size
  end

  def parse_photo_date(raw_date, photofile)
    if raw_date.present?
      parsed = raw_date.to_s.sub(/:/, "/").sub(/:/, "/").to_datetime rescue nil
      return parsed if parsed.present?
    end

    File.mtime(photofile)
  end

  def initialize_gang_location_state
    @location_info   = ::Gallery::Environ::LocationInfo.new
    @feature_options = []
    @lookup_notice   = nil
    @lookup_alert    = nil
  end

  def resolve_lookup_photo
    geotagged = @catalog.photos.where.not(latitude: nil, longitude: nil)
    if params[:photo_id].present?
      geotagged.find_by(id: params[:photo_id]) || @catalog.first_geotagged_photo
    else
      @catalog.first_geotagged_photo
    end
  end

  def apply_mtaani_lookup(source_photo)
    result = mtaani_client.locate(latitude: source_photo.latitude, longitude: source_photo.longitude)
    if result.error?
      @lookup_alert = result.error
    elsif !result.matched?
      @lookup_alert = "No MTAANI match found for #{source_photo.photo_dsc}."
    else
      @location_info   = result.location
      @feature_options = result.features
      @lookup_notice   = "Resolved from #{source_photo.photo_dsc}; review and apply."
    end
  end

  def mtaani_client
    ::Gallery::MtaaniClient.new
  end

  def respond_to_location_lookup
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(
          "catalog_gang_location_#{@catalog.id}",
          partial: "catalog/gang_location",
          locals:  gang_location_locals
        )
      end
      format.html do
        load_display_filter_state
        render :show, status: :ok
      end
    end
  end

  def gang_location_locals
    {
      catalog:         @catalog,
      location_info:   @location_info,
      feature_options: @feature_options,
      lookup_notice:   @lookup_notice,
      lookup_alert:    @lookup_alert
    }
  end

  def format_gang_location_notice(result)
    summary = [result.location.feature, result.location.local, result.location.region, result.location.nation].compact.join(", ")
    label   = summary.presence || "(cleared fields)"
    if result.total_count.zero?
      "No photos in catalog for location update."
    else
      "Assigned location #{label} across #{result.total_count} #{'photo'.pluralize(result.total_count)} (#{result.updated_count} updated, #{result.skipped_count} unchanged)."
    end
  end


# ----------------------------------------------------------
end    # class controller
