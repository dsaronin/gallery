class AddDisplayFilterToCatalogs < ActiveRecord::Migration[7.1]
  def change
    add_column :catalogs, :display_filter, :text
  end
end
