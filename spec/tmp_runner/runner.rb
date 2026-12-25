# frozen_string_literal: true
#
# apply_grouped_changes.rb -- applies reviewed, exact old-to-new changes in groups: every row of a group is written
# together in one transaction, or none is. For decisions Brian has approved name by name (first use: 22 Nov 2026,
# the masculine gender of Ishakidris, Baracidris, Kartidris and Quadrulicapito with the agreeing spellings
# hastifer, pilosus, sparsipilus and longus; Hong's published etymologies of three -capito genera; corrected
# Art. 30 citations in 18 derivations). Record: claude/gender-etymology-2026-11-16.md.
#
# Input TSV columns: group, kind, record_id, label, field, old, new   (empty old = the field is empty now)
#   kind name_gender  record_id = genus-group taxon id; field gender: names.gender of the taxon's name record
#   kind taxon_name   record_id = species-group taxon id; field name: names.name of the taxon's own name record
#                     (epithet, cleaned name and the taxon's name cache follow). The protonym's name record, which
#                     holds the original spelling, is never touched: the row is held if the record is shared.
#   kind protonym     record_id = protonym id; field one of PROTONYM_FIELDS; rows of one protonym are saved together
#                     (since 8 Dec 2026 including the three type-information fields)
#   kind taxon_delete record_id = taxon id; field status; old = 'unavailable misspelling', new empty. Deletes a
#                     misspelling record only: held unless its status and name are as given and nothing links to it
#                     (Taxon#what_links_here, as the taxon form's Delete). Before the delete the whole record (taxon,
#                     name, protonym id, what-links-here) is written to /app/tmp/deleted_taxon_<id>_<uuid>.json.
#                     Approved 22 Nov 2026 (Brian) for misspelling records that hold a correct original spelling.
#   kind type_name_taxon record_id = type_names id; field taxon_id; old = the linked taxon now, new = the taxon to
#                     link. Only for an approved correction of a type link to the wrong record of the same name: held
#                     unless the link is exactly `old`, both taxa have the same protonym, the new taxon is a valid
#                     species-group taxon and `label` is the name of the genus-group protonym that owns the type name.
#                     The record is written to /app/tmp/type_name_<id>_<uuid>.json first. Approved 22 Nov 2026 (Brian)
#                     for Calyptites; not for automatic use.
#   kind history_item_taxt record_id = history_items id; field taxt; old = the exact stored text; label = the name of
#                     the item's protonym. Approved 22 Nov 2026 (Brian) for the Calyptites history item.
#   kind history_item_add record_id = protonym id; field citation; old empty; label = the protonym's name;
#                     new = "type=T;object_protonym_id=P;object_taxon_id=X;reference_id=R;ref_key=K;pages=N".
#                     Adds one citation (a structured history item) to a line the protonym already has: held unless
#                     the protonym has items of type T for that other name, none of them cites reference R, R exists
#                     and its key is K, and T is in ADD_TYPES. The item takes rank, subtype and author-citation flag
#                     from the line and goes after the line's last citation that is not newer (the page shows a
#                     line's citations by date). Approved 6 Dec 2026 (Brian) for NGC citations AntCat lacks
#                     (bolton/compare_history.py, bolton/history_write_set.py).
#   Five kinds added 21 Dec 2026 (Brian's go) for the regression tests of antcat.org/database_scripts:
#   kind taxon_field  record_id = taxon id; label = its name; field one of
#                     current_taxon_id: only for an obsolete combination, to a taxon of the same protonym that is not
#                       itself an obsolete combination or misspelling;
#                     subfamily_id: only to the subfamily of the taxon's genus;
#                     original_combination: true or false; its protonym must have exactly one original combination after
#                       the group;
#                     protonym_id: only for an unavailable misspelling, to the protonym of its current taxon; if it is flagged
#                       as original combination, give an original_combination row (true to false) too.
#   kind reference_field record_id = reference id; label = its key; field year, year_suffix, stated_year or date; the
#                     rows of one reference are saved together and its key is made again; held if the new key is taken.
#   kind history_item_move record_id = history_items id; field protonym_id; label = the old protonym's name. Only
#                     together with a taxon_field protonym_id row between the same two protonyms. Goes last on the page.
#   kind history_item_delete record_id = history_items id; field taxt; old = the exact text, new empty; label as above.
#   kind protonym_delete record_id = protonym id; field name; old = its name, new empty. Only when no taxon, history
#                     item, notes page or other record refers to it (after the group's other rows).
#                     Deleted records are first written to /app/tmp/deleted_<kind>_<id>_<uuid>.json.
#   Three kinds added 21 Dec 2026 by AntCat: Etymology and grammar (Brian's go) for Leptogenys brevinodis Forel, 1915,
#   not a homonym of brevinoda Emery, 1914; folded in from its one-run copy (md5 b6912d8d). Not for automatic use:
#   kind taxon_status record_id = taxon id; fields status, current_taxon_id, homonym_replaced_by_id; the rows of one
#                     species-group taxon are saved together (AntCat validates the combination). label = the taxon's
#                     name when the row is applied, that is after any taxon_name row of the group.
#   kind history_item record_id = history_items id; fields type, reference_id, pages; the rows of one item are saved
#                     together (ReplacementNameFor to UnnecessaryReplacementNameFor). label = its protonym's name.
#   kind history_item_create record_id = protonym id; field = the new item's type (Taxt, JuniorSynonymOf or
#                     SeniorSynonymOf); old empty; new = a JSON object with taxt, or object_protonym_id, reference_id
#                     and pages, and optionally position (default last). label = the protonym's name. Held if an
#                     identical item exists. Its summary is HISTORY_ITEM_CREATE_SUMMARY, else HISTORY_ITEM_SUMMARY.
#                     To add a citation to a line that exists, use history_item_add.
#   Added 22 Dec 2026 by AntCat: Etymology and grammar (Brian's decisions on the homonym sheet of 22 Dec):
#   kind history_item_delete with field structured: a homonymy item, which has no text. old = every part of the item:
#                     "type=T;subtype=S;object_protonym_id=P;object_taxon_id=X;reference_id=R;pages=N" (empty parts
#                     kept); T is in DELETE_STRUCTURED_TYPES. Held unless all six parts are as stored and it has no taxt.
#   kind history_item_create also makes UnnecessaryReplacementNameFor (object_taxon_id; reference_id and pages optional).
#   kind taxon_status also takes unresolved_homonym (true or false).
#   Added 24 Dec 2026 by AntCat: Reference PDFs (Brian's yes to six page corrections):
#   kind protonym_authorship record_id = protonym id; field pages: the pages of the original description (the
#                     citation record, with its reference). label = "<name>|<reference id>": held unless the protonym
#                     has that name and that authorship reference, so a page can never land on another paper. The new
#                     value starts with a page number and keeps everything after the first page as it was (figures).
# `label` is the record's name as AntCat has it (the taxon's or protonym's name before the run).
#
# A group is held (nothing in it written) when any of its rows fails: record or label differs, the stored value is
# not exactly `old`, a name record is shared (with a protonym or with a taxon outside the group), validation fails,
# the save would change any column not in the input (apart from AntCat's whitespace tidy of notes_taxt), a stored
# value differs from `new` afterwards, or -- for a group with a name_gender row -- any species-group taxon in that
# genus is then not spelled for the genus's gender (the condition of the database script "Species-group taxa not
# spelled for their genus gender"), or any species-group name in it changed that is not a row of the group.
# Historical records are not checked for agreement (Brian, 22 Nov 2026: obsolete combinations keep the spelling of
# their source; unavailable names and misspellings are not current combinations): see HISTORICAL_STATUSES.
#
# Env:    MODE=check (default; always rolls back) | MODE=write; INPUT=/app/tmp/grouped_changes.tsv; ONLY=groups
#         NAME_GENDER_SUMMARY, TAXON_NAME_SUMMARY, PROTONYM_SUMMARY, TAXON_DELETE_SUMMARY: edit summaries (required
#         for the kinds used)
# Output: /app/tmp/apply_grouped_changes_<MODE>_<uuid>.tsv: result, group, kind, record_id, label, field, old, new,
#         detail
# Edits:  AntCatBot, automated_edit: true, one request_uuid, one `update` activity per record changed (the taxon
#         for a name_gender row, the name record for a taxon_name row, as the name form does; the protonym).
# Rollback: the dump taken before the run, or PaperTrail versions by request_uuid (old values in the input).
require 'digest'

ActiveRecord::Base.logger = nil
Rails.logger.level = :info

MODE = ENV.fetch('MODE', 'check')
raise 'MODE must be check or write' unless %w[check write].include?(MODE)
INPUT = ENV.fetch('INPUT', Rails.root.join('tmp', 'grouped_changes.tsv').to_s)
ONLY = ENV['ONLY']&.split(',')&.map(&:strip)
INPUT_COLUMNS = %w[group kind record_id label field old new].freeze
KIND_FIELDS = { 'name_gender' => %w[gender], 'taxon_name' => %w[name], 'taxon_delete' => %w[status],
                'type_name_taxon' => %w[taxon_id], 'history_item_taxt' => %w[taxt],
                'history_item_add' => %w[citation],
                'taxon_field' => %w[current_taxon_id subfamily_id original_combination protonym_id],
                'reference_field' => %w[year year_suffix stated_year date],
                'history_item_move' => %w[protonym_id], 'history_item_delete' => %w[taxt structured],
                'protonym_delete' => %w[name],
                'protonym_authorship' => %w[pages],
                'taxon_status' => %w[status current_taxon_id homonym_replaced_by_id unresolved_homonym],
                'history_item' => %w[type reference_id pages],
                'history_item_create' => %w[Taxt JuniorSynonymOf SeniorSynonymOf UnnecessaryReplacementNameFor] }.freeze
CREATE_KEYS = %w[taxt object_protonym_id object_taxon_id reference_id pages position].freeze
STRUCTURED_KEYS = %w[type subtype object_protonym_id object_taxon_id reference_id pages].freeze
DELETE_STRUCTURED_TYPES = %w[JuniorPrimaryHomonymOf JuniorSecondaryHomonymOf UnresolvedJuniorHomonymOf HomonymReplacedBy].freeze
DELETE_KINDS = %w[history_item_delete protonym_delete].freeze
REFERENCE_CACHES = %w[key_with_suffixed_year_cache plain_text_cache expanded_reference_cache].freeze
# Lines a citation may be added to (history_item_add): the kinds that are a list of citations for one statement.
ADD_TYPES = %w[StatusAsSpecies SubspeciesOf JuniorSynonymOf SeniorSynonymOf CombinationIn
               UnavailableInfrasubspecificName DeclaredUnavailableInfrasubspecificName].freeze
ADD_KEYS = %w[type object_protonym_id object_taxon_id reference_id ref_key pages].freeze
# notes_taxt: the public protonym note, added 22 Nov 2026 (Brian) to replace the four "Not resolved" gender notes;
# like the other fields, written only from an exact old value.
# primary_type_information_taxt, secondary_type_information_taxt, type_notes_taxt: added 8 Dec 2026 (Brian's yes) for
# the corrections from Bradley Reynolds's type-specimen workbooks. Written only from the exact old value; AntCat's taxt
# cleanup runs on save, and a stored text that differs from `new` rejects the group (nothing of it is kept).
PROTONYM_FIELDS = %w[gender_agreement_type part_of_speech_basis interpretation_status masculine_epithet
                     feminine_epithet neuter_epithet spelling_basis etymology_taxt etymology_source
                     etymology_pages etymology_translation etymology_derivation notes_taxt
                     primary_type_information_taxt secondary_type_information_taxt type_notes_taxt].freeze
SUMMARY = { 'name_gender' => ENV['NAME_GENDER_SUMMARY'], 'taxon_name' => ENV['TAXON_NAME_SUMMARY'],
            'protonym' => ENV['PROTONYM_SUMMARY'], 'taxon_delete' => ENV['TAXON_DELETE_SUMMARY'],
            'type_name_taxon' => ENV['TYPE_NAME_TAXON_SUMMARY'], 'history_item_taxt' => ENV['HISTORY_ITEM_TAXT_SUMMARY'],
            'history_item_add' => ENV['HISTORY_ITEM_ADD_SUMMARY'], 'taxon_field' => ENV['TAXON_FIELD_SUMMARY'],
            'reference_field' => ENV['REFERENCE_FIELD_SUMMARY'], 'history_item_move' => ENV['HISTORY_ITEM_MOVE_SUMMARY'],
            'history_item_delete' => ENV['HISTORY_ITEM_DELETE_SUMMARY'],
            'protonym_delete' => ENV['PROTONYM_DELETE_SUMMARY'], 'taxon_status' => ENV['TAXON_STATUS_SUMMARY'],
            'history_item' => ENV['HISTORY_ITEM_SUMMARY'], 'protonym_authorship' => ENV['PROTONYM_AUTHORSHIP_SUMMARY'],
            'history_item_create' => ENV['HISTORY_ITEM_CREATE_SUMMARY'] || ENV['HISTORY_ITEM_SUMMARY'] }.freeze
SPECIES_GROUP_TYPES = %w[Species Subspecies Infrasubspecies].freeze
HISTORICAL_STATUSES = [Status::OBSOLETE_COMBINATION, Status::UNAVAILABLE, Status::UNAVAILABLE_MISSPELLING].freeze

abort "No input file #{INPUT}" unless File.exist?(INPUT)

class Reject < StandardError; end

lines = File.readlines(INPUT, chomp: true, encoding: 'UTF-8').reject(&:empty?)
header = lines.shift.split("\t", -1)
abort "Input columns must be #{INPUT_COLUMNS.join(', ')}" unless header == INPUT_COLUMNS
rows = lines.map do |line|
  fields = line.split("\t", -1)
  abort "Input line with #{fields.size} fields: #{line[0, 80]}" unless fields.size == header.size
  header.zip(fields).to_h
end
rows.each do |r|
  allowed = KIND_FIELDS[r['kind']] || (r['kind'] == 'protonym' ? PROTONYM_FIELDS : nil)
  abort "Unknown kind #{r['kind']}" unless allowed
  abort "Field #{r['field']} not allowed for #{r['kind']}" unless allowed.include?(r['field'])
  abort "No edit summary for #{r['kind']} (set #{r['kind'].upcase}_SUMMARY)" if SUMMARY[r['kind']].to_s.strip.empty?
  abort "Unknown gender #{r['new']}" if r['kind'] == 'name_gender' && !Name::GENDERS.include?(r['new'])
  abort "A delete row must have old 'unavailable misspelling' and an empty new" if r['kind'] == 'taxon_delete' &&
    (r['old'] != Status::UNAVAILABLE_MISSPELLING || !r['new'].empty?)
  abort "A #{r['kind']} row must have an old value and an empty new" if DELETE_KINDS.include?(r['kind']) &&
    (r['old'].empty? || !r['new'].empty?)
  abort "Derivation with markup other than <i>: #{r['record_id']}" if r['field'] == 'etymology_derivation' &&
                                                                      r['new'].gsub(%r{</?i>}, '').match?(/[<>]/)
end
rows.select { |r| r['kind'] == 'history_item_add' }.each do |r|
  spec = r['new'].split(';', -1).to_h { |kv| kv.split('=', 2) }
  abort "history_item_add #{r['record_id']}: new must give #{ADD_KEYS.join(', ')}" unless spec.keys == ADD_KEYS
  abort "history_item_add #{r['record_id']}: old must be empty" unless r['old'].empty?
  abort "history_item_add #{r['record_id']}: type #{spec['type']} not allowed" unless ADD_TYPES.include?(spec['type'])
  abort "history_item_add #{r['record_id']}: no pages" if spec['pages'].to_s.strip.empty?
end
# several citations or items may be added to one protonym: those rows differ in `new`
dup = rows.group_by { |r| [r['kind'], r['record_id'], r['field'], %w[history_item_add history_item_create].include?(r['kind']) ? r['new'] : nil] }
          .select { |_, v| v.size > 1 }.keys
abort "Duplicate rows for #{dup.first.inspect}" if dup.any?
groups = rows.group_by { |r| r['group'] }
groups = groups.slice(*ONLY) if ONLY

bot = User.find_by!(name: 'AntCatBot')
uuid = SecureRandom.uuid
RequestStore.store[:current_request_uuid] = uuid
PaperTrail.request.whodunnit = bot.id.to_s
OUT = Rails.root.join('tmp', "apply_grouped_changes_#{MODE}_#{uuid}.tsv").to_s
puts "MODE=#{MODE} request_uuid=#{uuid} input=#{INPUT} md5=#{Digest::MD5.file(INPUT).hexdigest} " \
     "groups=#{groups.size} rows=#{groups.values.sum(&:size)}"

def blank_to_nil(value)
  value.to_s.empty? ? nil : value
end

def same?(stored, expected)
  stored.to_s == expected.to_s
end

def species_group_taxa_in(genus)
  scope = genus.type == 'Subgenus' ? Taxon.where(subgenus_id: genus.id) : Taxon.where(genus_id: genus.id)
  scope.where(type: SPECIES_GROUP_TYPES).includes(:name, :protonym).order(:id).to_a
end

# An ending that cannot belong to an adjective of this gender (first/second declension only).
def ending_disagrees?(epithet, gender)
  wrong = { 'masculine' => %w[a um], 'feminine' => %w[us um], 'neuter' => %w[us a] }[gender] || []
  wrong.any? { |ending| epithet.to_s.end_with?(ending) }
end

# The restrictions of a taxon_field row (see the header); raises Reject.
def check_taxon_field!(taxon, field, new)
  case field
  when 'current_taxon_id'
    to = Taxon.find_by(id: new.to_i) or raise Reject, "taxon #{new} not found"
    raise Reject, "#{taxon.id}: is #{taxon.status}, not an obsolete combination" unless taxon.status == Status::OBSOLETE_COMBINATION
    raise Reject, "#{taxon.id}: taxon #{to.id} has another protonym" unless to.protonym_id == taxon.protonym_id
    raise Reject, "#{taxon.id}: taxon #{to.id} is #{to.status}" if Status::PASS_THROUGH_NAMES.include?(to.status)
  when 'subfamily_id'
    genus = taxon.respond_to?(:genus) && taxon.genus
    raise Reject, "#{taxon.id}: not the subfamily of its genus" unless genus && genus.subfamily_id.to_s == new
  when 'original_combination'
    raise Reject, "#{taxon.id}: original_combination must be true or false" unless %w[true false].include?(new)
  when 'protonym_id'
    raise Reject, "#{taxon.id}: is #{taxon.status}, not a misspelling" unless taxon.status == Status::UNAVAILABLE_MISSPELLING
    raise Reject, "#{taxon.id}: not the protonym of its current taxon" unless taxon.current_taxon&.protonym_id.to_s == new
  end
end

def save_deleted!(kind, record, name, uuid)
  File.write(Rails.root.join('tmp', "deleted_#{kind}_#{record.id}_#{uuid}.json").to_s,
             JSON.pretty_generate({ record: record.attributes, name: name }))
end

def tidied_notes(record)
  return [] unless record.is_a?(Protonym) && record.notes_taxt_changed?
  record.notes_taxt.to_s.gsub(/\s+/, '') == record.notes_taxt_was.to_s.gsub(/\s+/, '') ? %w[notes_taxt] : []
end

def check_save!(record, fields, extra_allowed = [])
  raise Reject, "invalid: #{record.errors.full_messages.join('; ')}" unless record.valid?
  tidied = tidied_notes(record)
  extra = record.changes.keys - fields - extra_allowed - tidied
  raise Reject, "the save would also change #{extra.join(', ')}" if extra.any?
  record.save!
  changed = record.saved_changes.keys - fields - extra_allowed - tidied - %w[updated_at]
  raise Reject, "saved changes beyond the input: #{changed.join(', ')}" if changed.any?
  tidied
end

stats = Hash.new(0)
out = File.open(OUT, 'w')
out.puts %w[result group kind record_id label field old new detail].join("\t")

groups.each do |group, grows|
  result = 'held'
  details = {}
  begin
    ActiveRecord::Base.transaction do
      genus_rows = grows.select { |r| r['kind'] == 'name_gender' }
      name_rows = grows.select { |r| r['kind'] == 'taxon_name' }
      group_taxon_ids = (genus_rows + name_rows).map { |r| r['record_id'].to_i }
      genera = genus_rows.map { |r| Taxon.find_by(id: r['record_id'].to_i) or raise(Reject, "taxon #{r['record_id']} not found") }
      before = genera.to_h { |g| [g.id, species_group_taxa_in(g).to_h { |t| [t.id, t.name.name] }] }

      genus_rows.each do |r|
        taxon = Taxon.find(r['record_id'].to_i)
        raise Reject, "#{taxon.id}: not a genus or subgenus (#{taxon.type})" unless %w[Genus Subgenus].include?(taxon.type)
        name = taxon.name
        raise Reject, "#{taxon.id}: name differs (#{name.name} vs #{r['label']})" unless name.name == r['label']
        raise Reject, "#{taxon.id}: gender is #{name.gender.inspect}, not #{r['old'].inspect}" unless same?(name.gender, r['old'])
        others = Taxon.where(name_id: name.id).where.not(id: group_taxon_ids).pluck(:id)
        raise Reject, "#{taxon.id}: name record shared with taxa outside the group: #{others.first(5).join(', ')}" if others.any?
        raise Reject, "#{taxon.id}: name record used by a protonym" if Protonym.exists?(name_id: name.id)
        name.gender = r['new']
        check_save!(name, %w[gender])
        raise Reject, "#{taxon.id}: stored gender differs" unless name.reload.gender == r['new']
        taxon.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['name_gender']).update_columns(automated_edit: true)
      end

      name_rows.each do |r|
        taxon = Taxon.find_by(id: r['record_id'].to_i) or raise Reject, "taxon #{r['record_id']} not found"
        raise Reject, "#{taxon.id}: not a species-group taxon (#{taxon.type})" unless SPECIES_GROUP_TYPES.include?(taxon.type)
        name = taxon.name
        raise Reject, "#{taxon.id}: name differs (#{name.name} vs #{r['label']})" unless name.name == r['label']
        raise Reject, "#{taxon.id}: name is not the expected old spelling" unless same?(name.name, r['old'])
        raise Reject, "#{taxon.id}: name record used by a protonym (it holds the original spelling)" if Protonym.exists?(name_id: name.id)
        others = Taxon.where(name_id: name.id).where.not(id: taxon.id).pluck(:id)
        raise Reject, "#{taxon.id}: name record shared with taxa #{others.first(5).join(', ')}" if others.any?
        name.name = r['new']
        check_save!(name, %w[name], %w[epithet cleaned_name])
        raise Reject, "#{taxon.id}: stored name differs" unless name.reload.name == r['new']
        raise Reject, "#{taxon.id}: name cache not updated" unless taxon.reload.name_cache == r['new']
        name.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['taxon_name']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'type_name_taxon' }.each do |r|
        tn = TypeName.find_by(id: r['record_id'].to_i) or raise Reject, "type name #{r['record_id']} not found"
        raise Reject, "type name #{tn.id}: links taxon #{tn.taxon_id}, not #{r['old']}" unless tn.taxon_id.to_s == r['old']
        owner = tn.protonym or raise Reject, "type name #{tn.id}: no protonym owns it"
        raise Reject, "type name #{tn.id}: owner is #{owner.name.name}, not #{r['label']}" unless owner.name.name == r['label']
        from = Taxon.find_by(id: r['old'].to_i) or raise Reject, "taxon #{r['old']} not found"
        to = Taxon.find_by(id: r['new'].to_i) or raise Reject, "taxon #{r['new']} not found"
        raise Reject, "type name #{tn.id}: taxa #{from.id} and #{to.id} have different protonyms" unless from.protonym_id == to.protonym_id
        raise Reject, "type name #{tn.id}: taxon #{to.id} is #{to.status} #{to.type}, not a valid species-group taxon" unless
          to.status == Status::VALID && SPECIES_GROUP_TYPES.include?(to.type)
        File.write(Rails.root.join('tmp', "type_name_#{tn.id}_#{uuid}.json").to_s, JSON.pretty_generate(tn.attributes))
        tn.taxon_id = to.id
        check_save!(tn, %w[taxon_id])
        raise Reject, "type name #{tn.id}: stored taxon differs" unless tn.reload.taxon_id == to.id
        details[tn.id] = "type link #{from.id} -> #{to.id} (#{to.name.name})"
      end

      grows.select { |r| r['kind'] == 'history_item_taxt' }.each do |r|
        hi = HistoryItem.find_by(id: r['record_id'].to_i) or raise Reject, "history item #{r['record_id']} not found"
        raise Reject, "history item #{hi.id}: protonym is #{hi.protonym.name.name}, not #{r['label']}" unless hi.protonym.name.name == r['label']
        raise Reject, "history item #{hi.id}: taxt is not the expected old value" unless same?(hi.taxt, r['old'])
        hi.taxt = r['new']
        check_save!(hi, %w[taxt])
        raise Reject, "history item #{hi.id}: stored taxt differs" unless same?(hi.reload.taxt, r['new'])
        hi.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['history_item_taxt']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'taxon_status' }.group_by { |r| r['record_id'].to_i }.each do |tid, trows|
        taxon = Taxon.find_by(id: tid) or raise Reject, "taxon #{tid} not found"
        raise Reject, "#{tid}: not a species-group taxon (#{taxon.type})" unless SPECIES_GROUP_TYPES.include?(taxon.type)
        trows.each do |r|
          raise Reject, "#{tid}: name differs (#{taxon.name.name} vs #{r['label']})" unless taxon.name.name == r['label']
          raise Reject, "#{tid}: #{r['field']} is #{taxon[r['field']].inspect}, not #{r['old'].inspect}" unless same?(taxon[r['field']], r['old'])
          if r['field'] == 'unresolved_homonym'
            raise Reject, "#{tid}: unresolved_homonym must be true or false" unless %w[true false].include?(r['new'])
          elsif r['field'] != 'status' && !r['new'].empty?
            raise Reject, "#{tid}: taxon #{r['new']} (#{r['field']}) not found" unless Taxon.exists?(id: r['new'].to_i)
          end
          taxon[r['field']] = blank_to_nil(r['new'])
        end
        fields = trows.map { |r| r['field'] }
        check_save!(taxon, fields)
        taxon.reload
        trows.each do |r|
          raise Reject, "#{tid}: stored #{r['field']} differs from the input" unless same?(taxon[r['field']], r['new'])
        end
        details[tid] = "now #{taxon.status}#{", current taxon #{taxon.current_taxon.name.name}" if taxon.current_taxon}"
        taxon.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['taxon_status']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'history_item' }.group_by { |r| r['record_id'].to_i }.each do |hid, hrows|
        hi = HistoryItem.find_by(id: hid) or raise Reject, "history item #{hid} not found"
        hrows.each do |r|
          raise Reject, "history item #{hid}: protonym is #{hi.protonym.name.name}, not #{r['label']}" unless hi.protonym.name.name == r['label']
          raise Reject, "history item #{hid}: #{r['field']} is #{hi[r['field']].inspect}, not #{r['old'].inspect}" unless same?(hi[r['field']], r['old'])
          hi[r['field']] = blank_to_nil(r['new'])
        end
        check_save!(hi, hrows.map { |r| r['field'] })
        hi = HistoryItem.find(hid)
        hrows.each do |r|
          raise Reject, "history item #{hid}: stored #{r['field']} differs from the input" unless same?(hi[r['field']], r['new'])
        end
        details[hid] = "now reads: #{hi.to_taxt}"
        hi.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['history_item']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'history_item_add' }.group_by { |r| r['record_id'].to_i }.each do |pid, arows|
        p = Protonym.find_by(id: pid) or raise Reject, "protonym #{pid} not found"
        count_before = p.history_items.count
        added = []
        arows.each do |r|
          raise Reject, "#{pid}: name differs (#{p.name.name} vs #{r['label']})" unless p.name.name == r['label']
          spec = r['new'].split(';', -1).to_h { |kv| kv.split('=', 2) }
          ref = Reference.find_by(id: spec['reference_id'].to_i) or raise Reject, "#{pid}: reference #{spec['reference_id']} not found"
          unless ref.key_with_suffixed_year_cache == spec['ref_key']
            raise Reject, "#{pid}: reference #{ref.id} is #{ref.key_with_suffixed_year_cache}, not #{spec['ref_key']}"
          end
          line = HistoryItem.where(protonym_id: pid, type: spec['type'],
            object_protonym_id: blank_to_nil(spec['object_protonym_id']),
            object_taxon_id: blank_to_nil(spec['object_taxon_id'])).order(:position).to_a
          raise Reject, "#{pid}: no #{spec['type']} line for that name" if line.empty?
          raise Reject, "#{pid}: the #{spec['type']} line already cites reference #{ref.id}" if line.any? { |h| h.reference_id == ref.id }
          not_newer = line.select { |h| h.reference && h.reference.year <= ref.year }.last
          position = not_newer ? not_newer.position + 1 : line.first.position
          model = line.last
          hi = HistoryItem.create!(protonym_id: pid, type: spec['type'], rank: model.rank, subtype: model.subtype,
            force_author_citation: model.force_author_citation, object_protonym_id: model.object_protonym_id,
            object_taxon_id: model.object_taxon_id, reference_id: ref.id, pages: spec['pages'])
          PaperTrail.request(enabled: false) { hi.insert_at(position) }
          hi.reload
          unless hi.position == position && hi.reference_id == ref.id && same?(hi.pages, spec['pages']) && hi.taxt.blank?
            raise Reject, "#{pid}: the stored item differs from the input (position #{hi.position}, pages #{hi.pages.inspect})"
          end
          hi.create_activity(Activity::CREATE, bot, edit_summary: SUMMARY['history_item_add']).update_columns(automated_edit: true)
          added << "item #{hi.id} #{spec['type']} #{ref.key_with_suffixed_year_cache}: #{hi.pages} at #{position}"
        end
        positions = HistoryItem.where(protonym_id: pid).pluck(:position)
        unless positions.size == count_before + arows.size && positions.uniq.size == positions.size
          raise Reject, "#{pid}: positions not unique after the insert, or the item count is not #{count_before + arows.size}"
        end
        details[pid] = added.join('; ')
      end

      grows.select { |r| r['kind'] == 'taxon_field' }.group_by { |r| r['record_id'].to_i }.each do |tid, trows|
        taxon = Taxon.find_by(id: tid) or raise Reject, "taxon #{tid} not found"
        trows.each do |r|
          raise Reject, "#{tid}: name differs (#{taxon.name.name} vs #{r['label']})" unless taxon.name.name == r['label']
          raise Reject, "#{tid}: #{r['field']} is #{taxon[r['field']].inspect}, not #{r['old']}" unless same?(taxon[r['field']], r['old'])
          check_taxon_field!(taxon, r['field'], r['new'])
        end
        trows.each { |r| taxon[r['field']] = r['new'] }
        check_save!(taxon, trows.map { |r| r['field'] })
        taxon = Taxon.find(tid)
        trows.each { |r| raise Reject, "#{tid}: stored #{r['field']} differs" unless same?(taxon[r['field']], r['new']) }
        taxon.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['taxon_field']).update_columns(automated_edit: true)
      end
      # protonym_id too: on 21 Dec 2026 Eciton raptor kept its flag when it moved to the protonym of Eciton rapax
      grows.select { |r| r['kind'] == 'taxon_field' && %w[original_combination protonym_id].include?(r['field']) }.each do |r|
        pid = Taxon.find(r['record_id'].to_i).protonym_id
        count = Taxon.where(protonym_id: pid, original_combination: true).count
        raise Reject, "protonym #{pid}: #{count} original combinations after the group, not 1" unless count == 1
      end

      grows.select { |r| r['kind'] == 'reference_field' }.group_by { |r| r['record_id'].to_i }.each do |rid, rrows|
        ref = Reference.find_by(id: rid) or raise Reject, "reference #{rid} not found"
        key = ref.key_with_suffixed_year_cache
        rrows.each do |r|
          raise Reject, "reference #{rid}: key is #{key}, not #{r['label']}" unless key == r['label']
          raise Reject, "reference #{rid}: #{r['field']} is #{ref[r['field']].inspect}, not #{r['old']}" unless same?(ref[r['field']], r['old'])
          ref[r['field']] = blank_to_nil(r['new'])
        end
        ref.refresh_key_with_suffixed_year_cache
        new_key = ref.key_with_suffixed_year_cache
        taken = Reference.where(key_with_suffixed_year_cache: new_key).where.not(id: rid).pluck(:id)
        raise Reject, "reference #{rid}: key #{new_key} is taken by #{taken.join(', ')}" if new_key != key && taken.any?
        check_save!(ref, rrows.map { |r| r['field'] }, REFERENCE_CACHES)
        ref = Reference.find(rid)
        rrows.each { |r| raise Reject, "reference #{rid}: stored #{r['field']} differs" unless same?(ref[r['field']], r['new']) }
        raise Reject, "reference #{rid}: stored key differs" unless ref.key_with_suffixed_year_cache == new_key
        details[rid] = "key #{key} -> #{new_key}" if new_key != key
        ref.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['reference_field']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'history_item_move' }.each do |r|
        hi = HistoryItem.find_by(id: r['record_id'].to_i) or raise Reject, "history item #{r['record_id']} not found"
        raise Reject, "history item #{hi.id}: protonym is #{hi.protonym.name.name}, not #{r['label']}" unless hi.protonym.name.name == r['label']
        raise Reject, "history item #{hi.id}: protonym is #{hi.protonym_id}, not #{r['old']}" unless same?(hi.protonym_id, r['old'])
        unless grows.any? { |t| t['kind'] == 'taxon_field' && t['field'] == 'protonym_id' && t.values_at('old', 'new') == r.values_at('old', 'new') }
          raise Reject, "history item #{hi.id}: no taxon of the group moves between these protonyms"
        end
        hi.protonym_id = r['new'].to_i
        check_save!(hi, %w[protonym_id], %w[position])
        hi = HistoryItem.find(hi.id)
        raise Reject, "history item #{hi.id}: stored protonym differs" unless same?(hi.protonym_id, r['new'])
        positions = HistoryItem.where(protonym_id: hi.protonym_id).pluck(:position)
        raise Reject, "protonym #{hi.protonym_id}: positions not unique after the move" unless positions.uniq.size == positions.size
        raise Reject, "history item #{hi.id}: not last on the page" unless hi.position == positions.max
        details[hi.id] = "now on protonym #{hi.protonym_id} at #{hi.position}"
        hi.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['history_item_move']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'history_item_delete' }.each do |r|
        hi = HistoryItem.find_by(id: r['record_id'].to_i) or raise Reject, "history item #{r['record_id']} not found"
        raise Reject, "history item #{hi.id}: protonym is #{hi.protonym.name.name}, not #{r['label']}" unless hi.protonym.name.name == r['label']
        if r['field'] == 'structured'
          stored = STRUCTURED_KEYS.map { |key| "#{key}=#{hi[key]}" }.join(';')
          raise Reject, "history item #{hi.id}: is #{stored}, not #{r['old']}" unless stored == r['old']
          raise Reject, "history item #{hi.id}: a #{hi.type} item is not deleted here" unless DELETE_STRUCTURED_TYPES.include?(hi.type)
          raise Reject, "history item #{hi.id}: has taxt" if hi.taxt.present?
        else
          raise Reject, "history item #{hi.id}: taxt is not the expected old value" unless same?(hi.taxt, r['old'])
        end
        details[hi.id] = "deleted: #{hi.to_taxt}"
        save_deleted!('history_item', hi, hi.protonym.name.name, uuid)
        hi.destroy!
        hi.create_activity(Activity::DESTROY, bot, edit_summary: SUMMARY['history_item_delete']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'history_item_create' }.each do |r|
        p = Protonym.find_by(id: r['record_id'].to_i) or raise Reject, "protonym #{r['record_id']} not found"
        raise Reject, "#{p.id}: name differs (#{p.name.name} vs #{r['label']})" unless p.name.name == r['label']
        raise Reject, "#{p.id}: a create row must have an empty old" unless r['old'].empty?
        attrs = begin
          JSON.parse(r['new'])
        rescue JSON::ParserError => e
          raise Reject, "#{p.id}: new is not JSON (#{e.message[0, 60]})"
        end
        raise Reject, "#{p.id}: new must be a JSON object with #{CREATE_KEYS.join(', ')}" unless attrs.is_a?(Hash) && (attrs.keys - CREATE_KEYS).empty?
        same = { type: r['field'], taxt: attrs['taxt'], object_protonym_id: attrs['object_protonym_id'],
                 object_taxon_id: attrs['object_taxon_id'], reference_id: attrs['reference_id'], pages: attrs['pages'] }
        raise Reject, "#{p.id}: an identical #{r['field']} item exists" if p.history_items.where(same).exists?
        hi = p.history_items.new(attrs.merge('type' => r['field']))
        raise Reject, "#{p.id}: new #{r['field']} item invalid: #{hi.errors.full_messages.join('; ')}" unless hi.valid?
        hi.save!
        hi = HistoryItem.find(hi.id)
        positions = HistoryItem.where(protonym_id: p.id).pluck(:position)
        raise Reject, "#{p.id}: positions not unique after the new item" unless positions.uniq.size == positions.size
        details[p.id] = [details[p.id], "created item #{hi.id} at position #{hi.position}: #{hi.to_taxt}"].compact.join(' | ')
        hi.create_activity(Activity::CREATE, bot, edit_summary: SUMMARY['history_item_create']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'taxon_delete' }.each do |r|
        taxon = Taxon.find_by(id: r['record_id'].to_i) or raise Reject, "taxon #{r['record_id']} not found"
        raise Reject, "#{taxon.id}: status is #{taxon.status}, not #{r['old']}" unless taxon.status == r['old']
        raise Reject, "#{taxon.id}: name differs (#{taxon.name.name} vs #{r['label']})" unless taxon.name.name == r['label']
        links = taxon.what_links_here.all
        raise Reject, "#{taxon.id}: other records refer to it (#{links.size})" if taxon.what_links_here.any?
        record = { taxon: taxon.attributes, name: taxon.name.attributes, protonym_id: taxon.protonym_id,
                   what_links_here: links.map(&:to_s), versions: PaperTrail::Version.where(item_type: 'Taxon', item_id: taxon.id).count }
        File.write(Rails.root.join('tmp', "deleted_taxon_#{taxon.id}_#{uuid}.json").to_s, JSON.pretty_generate(record))
        name_id = taxon.name_id
        raise Reject, "#{taxon.id}: destroy failed: #{taxon.errors.full_messages.join('; ')}" unless taxon.destroy
        raise Reject, "#{taxon.id}: still present after destroy" if Taxon.exists?(taxon.id)
        details[taxon.id] = "deleted; name record #{name_id} #{Name.exists?(name_id) ? 'kept (shared)' : 'deleted with it'}"
        taxon.create_activity(Activity::DESTROY, bot, edit_summary: SUMMARY['taxon_delete']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'protonym' }.group_by { |r| r['record_id'].to_i }.each do |pid, prows|
        p = Protonym.find_by(id: pid) or raise Reject, "protonym #{pid} not found"
        prows.each do |r|
          raise Reject, "#{pid}: name differs (#{p.name.name} vs #{r['label']})" unless p.name.name == r['label']
          raise Reject, "#{pid}: #{r['field']} is not the expected old value" unless same?(p[r['field']], r['old'])
          p[r['field']] = blank_to_nil(r['new'])
        end
        fields = prows.map { |r| r['field'] }
        tidied = check_save!(p, fields)
        p.reload
        prows.each do |r|
          raise Reject, "#{pid}: stored #{r['field']} differs from the input" unless same?(p[r['field']], r['new'])
        end
        details[pid] = 'notes_taxt: whitespace tidied by the save' if tidied.any?
        p.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['protonym']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'protonym_authorship' }.each do |r|
        p = Protonym.find_by(id: r['record_id'].to_i) or raise Reject, "protonym #{r['record_id']} not found"
        citation = p.authorship
        stored_label = "#{p.name.name}|#{citation.reference_id}"
        raise Reject, "#{p.id}: name or reference differs (#{stored_label} vs #{r['label']})" unless stored_label == r['label']
        raise Reject, "#{p.id}: pages are #{citation.pages.inspect}, not #{r['old'].inspect}" unless same?(citation.pages, r['old'])
        unless r['new'].match?(/\A\d/) && r['new'].sub(/\A\d+/, '') == r['old'].sub(/\A\d+/, '')
          raise Reject, "#{p.id}: only the first page number may change (#{r['old'].inspect} to #{r['new'].inspect})"
        end
        citation.pages = r['new']
        check_save!(citation, %w[pages])
        raise Reject, "#{p.id}: stored pages differ" unless same?(Citation.find(citation.id).pages, r['new'])
        details[p.id] = "now #{citation.reference.key_with_suffixed_year_cache}: #{r['new']}"
        p.create_activity(Activity::UPDATE, bot, edit_summary: SUMMARY['protonym_authorship']).update_columns(automated_edit: true)
      end

      grows.select { |r| r['kind'] == 'protonym_delete' }.each do |r|
        p = Protonym.find_by(id: r['record_id'].to_i) or raise Reject, "protonym #{r['record_id']} not found"
        raise Reject, "#{p.id}: name differs (#{p.name.name})" unless [r['label'], r['old']].uniq == [p.name.name]
        raise Reject, "#{p.id}: still has taxa, history items or a notes page" if p.taxa.exists? || p.history_items.exists? || p.notes_page
        raise Reject, "#{p.id}: other records refer to it" if Protonyms::WhatLinksHere.new(p).any?
        save_deleted!('protonym', p, p.name.attributes.merge('authorship' => p.authorship.attributes), uuid)
        raise Reject, "#{p.id}: destroy failed: #{p.errors.full_messages.join('; ')}" unless p.destroy
        raise Reject, "#{p.id}: still present after destroy" if Protonym.exists?(p.id)
        p.create_activity(Activity::DESTROY, bot, edit_summary: SUMMARY['protonym_delete']).update_columns(automated_edit: true)
        details[p.id] = 'deleted'
      end

      genera.each do |g|
        g.reload
        gender = g.name.gender
        taxa = species_group_taxa_in(g)
        changed = taxa.select { |t| before[g.id][t.id] != t.name.name }.map(&:id) - group_taxon_ids
        raise Reject, "#{g.id}: names changed outside the group: #{changed.first(5).join(', ')}" if changed.any?
        unagreeing = taxa.reject { |t| HISTORICAL_STATUSES.include?(t.status) }.select do |t|
          p = t.protonym
          spelling = p.epithet_for_gender(gender)
          spelling.present? && !p.spelling_kept_against_agreement? && t.name.epithet != spelling
        end
        if unagreeing.any?
          raise Reject, "#{g.id}: not spelled for #{gender}: " +
                        unagreeing.first(5).map { |t| "#{t.id} #{t.name.name}" }.join(', ')
        end
        # Safeguard (Brian, 22 Nov 2026, after Calyptites antediluvianus): a name whose protonym records no three
        # forms is not skipped. An adjective or participle whose ending cannot be of this gender holds the group;
        # a name with no part of speech recorded and such an ending is reported for checking.
        unrecorded = taxa.reject { |t| HISTORICAL_STATUSES.include?(t.status) }.select do |t|
          p = t.protonym
          p.epithet_for_gender(gender).blank? && !p.spelling_kept_against_agreement? &&
            ending_disagrees?(t.name.epithet, gender)
        end
        adjectival = unrecorded.select { |t| %w[adjective participle].include?(t.protonym.gender_agreement_type) }
        if adjectival.any?
          raise Reject, "#{g.id}: no recorded forms, ending not #{gender}: " +
                        adjectival.first(5).map { |t| "#{t.id} #{t.name.name}" }.join(', ')
        end
        unknown = unrecorded.select { |t| t.protonym.gender_agreement_type.blank? }
        details[:genus] = "#{g.name.name}: #{taxa.size} species-group taxa, all spelled for #{gender}" +
                          (unknown.any? ? "; check (no part of speech): #{unknown.map { |t| "#{t.id} #{t.name.name}" }.join(', ')}" : '')
      end

      result = MODE == 'check' ? 'would_write' : 'written'
      raise ActiveRecord::Rollback if MODE == 'check'
    end
  rescue Reject => e
    result = 'held'
    details = { held: e.message }
  rescue ActiveRecord::ActiveRecordError => e
    result = 'error'
    details = { error: "#{e.class}: #{e.message}" }
  end
  stats[result] += 1
  grows.each do |r|
    detail = details[:held] || details[:error] || details[r['record_id'].to_i] || ''
    out.puts [result, group, r['kind'], r['record_id'], r['label'], r['field'], r['old'], r['new'], detail]
      .map { |v| v.to_s.gsub(/[\t\r\n]+/, ' ') }.join("\t")
  end
  puts "  #{result} #{group} (#{grows.size} rows) #{details[:held] || details[:error] || details[:genus]}"
  # 21 Dec 2026: what each changed record reads afterwards, so that the dry run shows it (the lines carry the result
  # word because run_grouped_write.sh prints only such lines).
  details.each { |k, v| puts "  #{result} detail #{k}: #{v.to_s.gsub(/\s+/, ' ')}" unless %i[held error genus].include?(k) }
end
out.close
stats.sort.each { |k, v| puts format('  groups %-20s %6d', k, v) }
puts "request_uuid=#{uuid}"
puts "Wrote #{OUT}"
