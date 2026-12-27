class PhotoController < ApplicationController
  CollectionSpec = Data.define(:kind, :plural, :model_class, :join_assoc, :foreign_key, :param_key, :state_setter)

  COLLECTION_SPECS = {
    portfolio: CollectionSpec.new(
      kind:         :portfolio,
      plural:       "portfolios",
      model_class:  Portfolio,
      join_assoc:   :portfolio_items,
      foreign_key:  :portfolio_id,
      param_key:    :portfolio_id,
      state_setter: :current_portfolio_id=
    ),
    exhibition: CollectionSpec.new(
      kind:         :exhibition,
      plural:       "exhibitions",
      model_class:  Exhibition,
      join_assoc:   :exhibition_items,
      foreign_key:  :exhibition_id,
      param_key:    :exhibition_id,
      state_setter: :current_exhibition_id=
    )
  }.freeze

  before_action :validate_photo, only: %i[
    show update assign_tag remove_tag
    assign_portfolio remove_portfolio assign_exhibition remove_exhibition
    lookup_location assign_location
  ]
 
  def show
    @prev_photo = @photo.prev_in_catalog
    @next_photo = @photo.next_in_catalog
    load_photo_show_collections
    initialize_photo_location_state
  end

  def lookup_location
    initialize_photo_location_state

    if @photo.latitude.blank? || @photo.longitude.blank?
      @lookup_alert = "Photo has no geotag coordinates for MTAANI lookup."
    else
      apply_photo_mtaani_lookup
    end

    respond_to_photo_location_lookup
  end

  def assign_location
    location_info = ::Gallery::Environ::LocationInfo.from_params(params)

    if @photo.update(location_info.to_photo_attributes)
      initialize_photo_location_state
      @lookup_notice = "Location saved."
      respond_to_photo_location_save
    else
      head :unprocessable_entity
    end
  end

  def update
    if @photo.update(photo_params)
      respond_to do |format|
        format.turbo_stream
        format.html do
          if turbo_frame_request?
            render partial: "photo/star_rating", locals: { photo: @photo }
          else
            redirect_back fallback_location: catalog_path(@photo.catalog)
          end
        end
      end
    else
      head :unprocessable_entity
    end
  end

  def assign_tag
    tag = Tag.find(params[:tag_id])
    @photo.tags << tag unless @photo.tags.include?(tag)
    gallery_state.set_active_tag!(tag)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to photo_path(@photo) }
    end
  end

  def remove_tag
    tag = Tag.find(params[:tag_id])
    @photo.tags.destroy(tag)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to photo_path(@photo) }
    end
  end

  def assign_portfolio
    assign_collection_item(COLLECTION_SPECS[:portfolio])
  end

  def remove_portfolio
    remove_collection_item(COLLECTION_SPECS[:portfolio])
  end

  def assign_exhibition
    assign_collection_item(COLLECTION_SPECS[:exhibition])
  end

  def remove_exhibition
    remove_collection_item(COLLECTION_SPECS[:exhibition])
  end

  private

  def assign_collection_item(spec)
    record = spec.model_class.find_by(id: params[spec.param_key])
    if record
      items = @photo.public_send(spec.join_assoc)
      items.create!(spec.foreign_key => record.id) unless items.exists?(spec.foreign_key => record.id)
      gallery_state.public_send(spec.state_setter, record.id)
    end

    respond_to_collection_mutation(spec)
  end

  def remove_collection_item(spec)
    item = @photo.public_send(spec.join_assoc).find_by(spec.foreign_key => params[spec.param_key])
    item&.destroy

    respond_to_collection_mutation(spec)
  end

  def respond_to_collection_mutation(spec)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(
          "photo_#{spec.plural}_#{@photo.id}",
          partial: "photo/collection_memberships",
          locals: { photo: @photo, kind: spec.kind }
        )
      end
      format.html { redirect_to photo_path(@photo) }
    end
  end

  def photo_params
    params.require(:photo).permit(:stars, :photo_dsc, :notes, :talent_id)
  end

  def load_photo_show_collections
    @assigned_tags  = @photo.tags.includes(:category).order("categories.name, tags.name")
    @categories     = Category.includes(:tags).order(:name)
    @available_tags = Tag.where.not(id: @photo.tag_ids).order(:name)
  end

  def initialize_photo_location_state
    @location_info   = @photo.location_info
    @feature_options = [@location_info.feature].compact_blank
    @lookup_notice   = nil
    @lookup_alert    = nil
  end

  def apply_photo_mtaani_lookup
    result = mtaani_client.locate(latitude: @photo.latitude, longitude: @photo.longitude)
    if result.error?
      @lookup_alert = result.error
    elsif !result.matched?
      @lookup_alert = "No MTAANI match found for #{@photo.photo_dsc}."
    else
      @location_info   = result.location
      @feature_options = ([result.location.feature] + result.features).compact_blank.uniq
      @lookup_notice   = "Resolved from MTAANI; review and save."
    end
  end

  def mtaani_client
    ::Gallery::MtaaniClient.new
  end

  def respond_to_photo_location_lookup
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(
          "photo_location_#{@photo.id}",
          partial: "photo/location",
          locals:  photo_location_locals
        )
      end
      format.html do
        load_photo_show_collections
        render :show, status: :ok
      end
    end
  end

  def respond_to_photo_location_save
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.replace(
            "photo_specs_#{@photo.id}",
            partial: "photo/specs",
            locals:  { photo: @photo }
          ),
          turbo_stream.replace(
            "photo_location_#{@photo.id}",
            partial: "photo/location",
            locals:  photo_location_locals
          )
        ]
      end
      format.html { redirect_to photo_path(@photo), notice: @lookup_notice }
    end
  end

  def photo_location_locals
    {
      photo:           @photo,
      location_info:   @location_info,
      feature_options: @feature_options,
      lookup_notice:   @lookup_notice,
      lookup_alert:    @lookup_alert
    }
  end

# ------------------------------------------------------------------------------
  def validate_photo()
    @photo = Photo.find(params[:id])
    true     # returning true continues controller action
    
  rescue ActiveRecord::RecordNotFound
    puts "SHOW: ERROR NOT FOUND"
      flash[:notice] = "photo not found"
      flash[:show_flash] = true
      redirect_back fallback_location: root_path
      false
  end

# ------------------------------------------------------------------------------

end   # controller
