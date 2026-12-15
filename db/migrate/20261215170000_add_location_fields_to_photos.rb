# frozen_string_literal: true

class AddLocationFieldsToPhotos < ActiveRecord::Migration[7.1]
  def change
    change_table :photos, bulk: true do |t|
      t.string :location_local
      t.string :location_region
      t.string :location_nation
      t.string :location_feature
    end
  end
end
