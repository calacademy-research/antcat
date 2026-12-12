# frozen_string_literal: true

# One statement of a protonym's taxonomic history ("junior synonym of", "combination in"...), with its reference and
# the other name it is about (table `history_items`).
class HistoryItem < ApplicationRecord
  include CleanupAndConvertTaxtColumns
  include Trackable

  TYPES = History::Definitions::TYPES
  TYPE_ATTRIBUTES = [
    :taxt, :subtype,
    :picked_value, :text_value,
    :object_protonym, :object_taxon,
    :reference, :pages,
    :force_author_citation
  ]
  OPTIONAL_TYPE_ATTRIBUTES = [:force_author_citation]

  PAGES_MAX_LENGTH = 50
  VALID_PAGES_REGEX = /\A[^;<>{}]*\z/ # Allow any format except weird characters for now.

  TEXT_VALUE_MAX_LENGTH = 50

  # Printed right after the citation, exactly as in the source: "[Myrmicidae]", "[provisional]",
  # "(see note in bibliography)". May hold taxt tags.
  CITATION_NOTE_MAX_LENGTH = 255
  NOMEN_NUDUM_NAME_REGEX = %r{\A(?:[[:alpha:] .-]|</?i>)+\z}
  CITATION_NOTE_TAG = '\\{[a-z]+ \\d+\\}|\\{(?:missing[0-9]?|unmissing|misspelling) (?:<i>)?[^{}<>;]+(?:</i>)?\\}'
  CITATION_NOTE_PART = "[^\\[\\]();{}<>]|#{CITATION_NOTE_TAG}|</?i>"
  CITATION_NOTE_TEXT = "(?:#{CITATION_NOTE_PART}|\\((?:#{CITATION_NOTE_PART})*\\))*"
  # One bracketed or parenthesized note; braces only as taxt tags, angle brackets only as <i>; parentheses inside
  # may nest one level.
  VALID_CITATION_NOTE_REGEX = /\A(?:\[#{CITATION_NOTE_TEXT}\]|\(#{CITATION_NOTE_TEXT}\))\z/
  VALID_TEXT_VALUE_REGEX = /\A[^;{}]*\z/ # Allow any format except weird characters for now.

  self.inheritance_column = :_type_column_disabled

  delegate :groupable?, :type_label, to: :definition

  belongs_to :protonym
  belongs_to :reference, optional: true
  belongs_to :object_protonym, optional: true, class_name: 'Protonym'
  belongs_to :object_taxon, optional: true, class_name: 'Taxon'

  has_one :terminal_taxon, through: :protonym
  has_many :terminal_taxa, through: :protonym, source: :terminal_taxon

  validates :rank, inclusion: { in: Rank::AntCatSpecific::TYPE_SPECIFIC_HISTORY_ITEM_TYPES, allow_nil: true }
  validates :type, inclusion: { in: TYPES }

  validate :validate_type_specific_attributes
  with_options if: :relational? do
    validates :pages,
      length: { maximum: PAGES_MAX_LENGTH },
      format: { with: VALID_PAGES_REGEX, allow_nil: true, message: "cannot contain: ; < > { }" }
    validates :text_value,
      length: { maximum: TEXT_VALUE_MAX_LENGTH },
      format: { with: VALID_TEXT_VALUE_REGEX, allow_nil: true, message: "cannot contain: ; { }" }

    validate :validate_subtype
    validate :validate_optional_reference_and_pages
    validate :validate_object_protonym_not_same_as_protonym
  end
  validate :validate_citation_note
  validate :validate_emendation_object_taxon, if: -> { type == History::Definitions::EMENDATION }
  validate :validate_nomen_nudum_name, if: -> { type == History::Definitions::NOMEN_NUDUM_CITATION }

  before_validation :cleanup_and_convert_taxts
  before_validation :italicize_misspelled_spelling, if: -> { type == History::Definitions::MISSPELLED_AS }

  scope :persisted, -> { where.not(id: nil) }
  scope :unranked_and_for_rank, ->(taxon_type) { where(rank: [nil, taxon_type]) }

  scope :relational, -> { where.not(type: History::Definitions::TAXT) }
  scope :taxts_only, -> { where(type: History::Definitions::TAXT) }
  scope :visible_as_object, -> { where(type: History::Definitions::VISIBLE_AS_OBJECT) }

  # Type scopes (the "_relitems" suffixes were added to make greping easier).
  scope :combination_in_relitems, -> { where(type: History::Definitions::COMBINATION_IN) }
  scope :form_descriptions_relitems, -> { where(type: History::Definitions::FORM_DESCRIPTIONS) }
  scope :senior_synonym_of_relitems, -> { where(type: History::Definitions::SENIOR_SYNONYM_OF) }
  scope :junior_synonym_of_relitems, -> { where(type: History::Definitions::JUNIOR_SYNONYM_OF) }
  scope :replacement_name_for_relitems, -> { where(type: History::Definitions::REPLACEMENT_NAME_FOR) }
  scope :subspecies_of_relitems, -> { where(type: History::Definitions::SUBSPECIES_OF) }

  acts_as_list scope: :protonym, touch_on_update: false
  has_paper_trail
  strip_attributes only: [:taxt, :rank, :subtype, :picked_value, :text_value, :pages, :citation_note],
    replace_newlines: true
  trackable parameters: proc { { protonym_id: protonym_id } }

  def standard_format?
    return true if relational?
    Taxt::StandardHistoryItemFormats.new(taxt).standard?
  end

  def taxt_type?
    type == History::Definitions::TAXT
  end

  def relational?
    !taxt_type?
  end

  def to_taxt template_name = :default
    return taxt if taxt_type?

    if groupable?
      item_template_to_taxt template_name, grouped_item_taxts: groupable_template_to_taxt
    else
      item_template_to_taxt template_name
    end
  end

  def item_template_to_taxt template_name, vars = {}
    return taxt if taxt_type?

    definition.render_template(template_name, self, vars)
  end

  def groupable_template_to_taxt
    groupable_template_content % groupable_template_vars(self)
  end

  def citation_taxt
    raise 'not supported' if taxt_type?
    return unless reference_id || pages

    "#{Taxt.ref(reference_id || 'REFERENCE_ID MISSING')}: #{pages || 'PAGES_MISSING'}#{" #{citation_note}" if citation_note}"
  end
  alias_method :citation, :citation_taxt

  def group_key template_name = :default
    definition.group_key(self, template_name)
  end

  def ids_from_taxon_tags
    Taxt.extract_ids_from_taxon_tags(taxt)
  end

  def underscored_type
    type.underscore
  end

  def definition
    @_definition ||= History::Definition.from_type(type)
  end

  private

    delegate :groupable_template_content, :groupable_template_vars,
      :optional_attributes, to: :definition, private: true

    def cleanup_and_convert_taxts
      cleanup_and_convert_taxt_columns :taxt, :citation_note
    end

    # A misspelling of a genus- or species-group name is printed in italics, as the converted lines are
    # ("<i>atrata</i>"); an editor who types the spelling without "<i>" gets it in italics (Bradley Reynolds,
    # 11 Dec 2026: "4spinosus" showed in roman). Family-group spellings stay roman, as AntCat prints them.
    def italicize_misspelled_spelling
      return if text_value.blank? || text_value.match?(/<(i|em)>/i)
      return unless protonym && (protonym.genus_group_name? || protonym.species_group_name?)

      # Runs before strip_attributes, so the spelling is stripped here.
      self.text_value = "<i>#{text_value.strip}</i>"
    end

    def validate_type_specific_attributes
      return unless type.in?(TYPES)

      required_presence = definition.validates_presence_of
      required_absence = TYPE_ATTRIBUTES - required_presence - optional_attributes - OPTIONAL_TYPE_ATTRIBUTES

      validates_presence_of(required_presence) if required_presence.present?
      validates_absence_of(required_absence) if required_absence.present?
    end

    # The name is rendered inside an {unmissing} tag: letters, spaces, hyphens, full stops and italics only.
    def validate_nomen_nudum_name
      return if text_value.blank? || text_value.match?(NOMEN_NUDUM_NAME_REGEX)

      errors.add :text_value, 'must be the name as printed: letters, spaces, hyphens, full stops, and <i> italics only'
    end

    def validate_citation_note
      return if citation_note.blank?

      if taxt_type? || !reference || !pages
        errors.add :citation_note, 'is only for items with a reference and pages'
      elsif citation_note.length > CITATION_NOTE_MAX_LENGTH
        errors.add :citation_note, "is too long (maximum is #{CITATION_NOTE_MAX_LENGTH} characters)"
      elsif !citation_note.match?(VALID_CITATION_NOTE_REGEX)
        errors.add :citation_note, 'must be one note in square brackets or parentheses, without ";" (braces only as tags)'
      end
    end

    # An unjustified emendation names its own record, which must have that status; the other kinds have none.
    def validate_emendation_object_taxon
      if subtype == History::Definitions::EMENDATION_UNJUSTIFIED
        if object_taxon.nil?
          errors.add :object_taxon, "must be set to the unjustified emendation's own record"
        elsif !object_taxon.unjustified_emendation?
          errors.add :object_taxon, "must have the status 'unjustified emendation'"
        else
          validate_unjustified_emendation_record
        end
      elsif object_taxon
        errors.add :object_taxon, 'is only for an unjustified emendation'
      end
    end

    # The linked record must emend this name: its current taxon, the name in its original spelling, belongs to this
    # protonym. And the emended spelling given here must be the record's own (it shows in neither the line nor the
    # group key, so a mismatch would go unseen; review of #1617).
    def validate_unjustified_emendation_record
      unless object_taxon.current_taxon&.protonym_id == protonym_id
        errors.add :object_taxon, 'must be an unjustified emendation of this name (its current taxon has another protonym)'
      end

      epithet = object_taxon.name&.epithet
      return if text_value.blank? || epithet.blank?
      return if text_value.gsub(%r{</?i>}, '').strip == epithet

      errors.add :text_value, "must be the spelling of the linked record (#{epithet})"
    end

    def validate_subtype
      return unless type.in?(TYPES) # An unknown type fails `validates :type` (it has no definition).
      return unless (subtypes = definition.subtypes)
      validates_inclusion_of :subtype, in: subtypes
    end

    def validate_object_protonym_not_same_as_protonym
      return if object_protonym_id != protonym_id
      errors.add :object_protonym, "cannot be the same as the history item's protonym"
    end

    def validate_optional_reference_and_pages
      return unless type.in?(TYPES)
      return unless optional_attributes.include?(:reference) || optional_attributes.include?(:pages)
      return if reference_and_pages_both_blank_or_present?

      errors.add :base, "Reference and pages can't be blank if one of them is not"
    end

    def reference_and_pages_both_blank_or_present?
      return true if reference && pages
      return true if !reference && !pages

      false
    end
end
