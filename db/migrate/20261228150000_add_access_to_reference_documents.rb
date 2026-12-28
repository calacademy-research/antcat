# frozen_string_literal: true

# Who may open a PDF stored by AntCat: by the age of the publication, always free, or always with sign-in
# (Brian Fisher, 2026-12-27). See `ReferenceDocument#free_for_everyone?`.
class AddAccessToReferenceDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column :reference_documents, :access, :string, null: false, default: 'by_age'
  end
end
