# frozen_string_literal: true

# How to run: on a throwaway branch of calacademy-research/antcat, copy this file to spec/tmp_runner/ and the runner to
# spec/tmp_runner/runner.rb, push (CI runs it against MySQL), read the RSpec job, delete the branch. Never merge it.
require 'rails_helper'

describe 'apply_grouped_changes.rb, kinds of 21 Dec 2026' do # rubocop:disable RSpec/DescribeClass
  let(:input) { Rails.root.join('tmp/runner_spec.tsv').to_s }

  before { create :user, name: 'AntCatBot' }

  def run mode, rows
    File.write(input, ([%w[group kind record_id label field old new]] + rows).map { |r| r.join("\t") }.join("\n") + "\n")
    env = { 'MODE' => mode, 'INPUT' => input }
    %w[TAXON_FIELD REFERENCE_FIELD HISTORY_ITEM_MOVE HISTORY_ITEM_DELETE HISTORY_ITEM_TAXT PROTONYM_DELETE TAXON_DELETE
       TAXON_NAME TAXON_STATUS HISTORY_ITEM PROTONYM_AUTHORSHIP].each { |k| env["#{k}_SUMMARY"] = 'why' }
    env.each { |k, v| ENV[k] = v }
    out = StringIO.new
    old, $stdout = $stdout, out
    begin
      load Rails.root.join('spec/tmp_runner/runner.rb').to_s
    ensure
      $stdout = old
    end
    warn out.string
    out.string
  end

  describe 'taxon_field' do
    let(:valid) { create :species, name_string: 'Lasius niger' }
    let(:middle) { create :species, :obsolete_combination, name_string: 'Formica nigra', current_taxon: valid, protonym: valid.protonym }
    let(:old) { create :species, :obsolete_combination, name_string: 'Atta nigra', current_taxon: middle, protonym: valid.protonym }

    def row field, from, to, taxon = old
      ['G', 'taxon_field', taxon.id, taxon.name_cache, field, from, to]
    end

    it 'sets the current taxon, only in write mode' do
      expect(run('check', [row('current_taxon_id', middle.id, valid.id)])).to include 'would_write'
      expect(old.reload.current_taxon).to eq middle
      expect(run('write', [row('current_taxon_id', middle.id, valid.id)])).to match(/^  written G/)
      expect(old.reload.current_taxon).to eq valid
      expect(Activity.last).to have_attributes(automated_edit: true, edit_summary: 'why', trackable_id: old.id)
    end

    it 'holds a current taxon of another protonym, and a wrong old value' do
      other = create :species
      expect(run('write', [row('current_taxon_id', middle.id, other.id)])).to include 'another protonym'
      expect(run('write', [row('current_taxon_id', valid.id, valid.id)])).to include 'held'
      expect(old.reload.current_taxon).to eq middle
    end

    it 'sets the subfamily to that of the genus only' do
      stale = create :subfamily
      taxon = create :species
      taxon.update!(subfamily: stale)
      right = taxon.genus.subfamily_id
      expect(run('write', [row('subfamily_id', stale.id, create(:subfamily).id, taxon)])).to include 'not the subfamily of its genus'
      expect(run('write', [row('subfamily_id', stale.id, right, taxon)])).to match(/^  written G/)
      expect(taxon.reload.subfamily_id).to eq right
    end

    it 'keeps exactly one original combination' do
      misspelling = create :species, :unavailable_misspelling, :original_combination, name_string: 'Lasius nigre',
        current_taxon: valid, protonym: valid.protonym
      expect(run('write', [row('original_combination', 'true', 'false', misspelling)])).to include '0 original combinations'
      valid.update!(original_combination: true)
      expect(run('write', [row('original_combination', 'true', 'false', misspelling)])).to match(/^  written G/)
      expect(misspelling.reload.original_combination).to eq false
      single = create :species
      expect(run('write', [row('original_combination', 'false', 'true', single)])).to match(/^  written G/)
    end
  end

  describe 'protonym_authorship' do
    let(:protonym) { create :protonym, :species_group, protonym_name_string: 'Aenictus sirenicus' }
    let(:citation) { protonym.authorship }
    let(:label) { "Aenictus sirenicus|#{citation.reference_id}" }

    before { citation.update!(pages: '54, figs. 1-2') }

    def row old, new, text = label
      ['G', 'protonym_authorship', protonym.id, text, 'pages', old, new]
    end

    it 'changes the first page only in write mode, and nothing else' do
      before = protonym.reload.attributes
      expect(run('check', [row('54, figs. 1-2', '53, figs. 1-2')])).to include 'would_write'
      expect(citation.reload.pages).to eq '54, figs. 1-2'
      expect(run('write', [row('54, figs. 1-2', '53, figs. 1-2')])).to match(/^  written G/)
      expect(citation.reload.pages).to eq '53, figs. 1-2'
      expect(protonym.reload.attributes).to eq before
      expect(Activity.last).to have_attributes(automated_edit: true, edit_summary: 'why', trackable: protonym)
      expect(run('write', [row('53, figs. 1-2', '54, figs. 1-2')])).to match(/^  written G/)
    end

    it 'holds a wrong old value, another name or reference, and a change to the figures' do
      expect(run('write', [row('55, figs. 1-2', '53, figs. 1-2')])).to include 'held'
      expect(run('write', [row('54, figs. 1-2', '53, figs. 1-2', "Aenictus other|#{citation.reference_id}")])).to include 'held'
      expect(run('write', [row('54, figs. 1-2', '53, figs. 1-2', "Aenictus sirenicus|#{citation.reference_id + 1}")])).to include 'held'
      expect(run('write', [row('54, figs. 1-2', '53')])).to include 'only the first page number'
      expect(citation.reload.pages).to eq '54, figs. 1-2'
    end
  end

  it 'changes a reference year and stated year with its key' do
    ref = create :article_reference, author_string: 'Wong, T.', year: 2020, stated_year: '2021', date: '20210207'
    rows = [['G', 'reference_field', ref.id, 'Wong, 2020', 'year', '2020', '2021'],
            ['G', 'reference_field', ref.id, 'Wong, 2020', 'stated_year', '2021', '2020']]
    expect(run('write', rows)).to match(/^  written G/)
    expect(ref.reload).to have_attributes(year: 2021, stated_year: '2020', key_with_suffixed_year_cache: 'Wong, 2021')

    other = create :article_reference, author_string: 'Wong, T.', year: 2019
    expect(run('write', [['G', 'reference_field', other.id, 'Wong, 2019', 'year', '2019', '2021']])).to include 'is taken'
    expect(other.reload.year).to eq 2019
  end

  describe 'a protonym that holds only misspellings' do
    let(:right) { create :species, :original_combination, name_string: 'Eciton rapax' }
    let(:wrong) { create :protonym, :species_group, protonym_name_string: 'Eciton raptor' }
    let(:misspelling) { create :species, :unavailable_misspelling, name_string: 'Eciton raptor', protonym: wrong, current_taxon: right }
    let(:gone) { create :history_item, :taxt, taxt: '[Unavailable name.]', protonym: wrong }
    let(:note) { create :history_item, :taxt, taxt: "[Note: {taxac #{misspelling.id}}, see.]", protonym: wrong }

    let(:rows) do
      new_taxt = "[Note: {taxac #{misspelling.id}}, moved.]"
      [
        ['R', 'taxon_field', misspelling.id, 'Eciton raptor', 'protonym_id', wrong.id, right.protonym_id],
        ['R', 'history_item_taxt', note.id, 'Eciton raptor', 'taxt', note.taxt, new_taxt],
        ['R', 'history_item_move', note.id, 'Eciton raptor', 'protonym_id', wrong.id, right.protonym_id],
        ['R', 'history_item_delete', gone.id, 'Eciton raptor', 'taxt', gone.taxt, ''],
        ['R', 'protonym_delete', wrong.id, 'Eciton raptor', 'name', 'Eciton raptor', '']
      ]
    end

    before { create_list :history_item, 2, :taxt, protonym: right.protonym }

    it 'moves the taxon and the note, and deletes the protonym' do
      expect(run('check', rows)).to include 'would_write'
      expect(Protonym.exists?(wrong.id)).to eq true
      expect(run('write', rows)).to match(/^  written R/)
      expect(misspelling.reload.protonym).to eq right.protonym
      expect(right.protonym.history_items.reload.map(&:position)).to eq [1, 2, 3]
      expect(note.reload).to have_attributes(protonym: right.protonym, position: 3, taxt: "[Note: {taxac #{misspelling.id}}, moved.]")
      expect(HistoryItem.exists?(gone.id)).to eq false
      expect(Protonym.exists?(wrong.id)).to eq false
      expect(DatabaseScripts::ProtonymsWithoutATerminalTaxon.new.results.to_a).to eq []
    end

    it 'is held when the misspelling brings a second original combination' do
      misspelling.update!(original_combination: true)
      expect(run('write', rows)).to include '2 original combinations'
      expect(misspelling.reload.protonym).to eq wrong
      flag = ['R', 'taxon_field', misspelling.id, 'Eciton raptor', 'original_combination', 'true', 'false']
      expect(run('write', [flag] + rows)).to match(/^  written R/)
    end

    it 'keeps everything when the protonym still has an item' do
      expect(run('write', rows.reject { |r| r[1] == 'history_item_delete' })).to include 'still has taxa, history items'
      expect(misspelling.reload.protonym).to eq wrong
      expect(note.reload.protonym).to eq wrong
    end
  end

  describe 'a homonym that is not one (Leptogenys brevinodis)' do
    let(:senior) { create :species, name_string: 'Leptogenys intermedia' }
    let(:replacement) { create :species, name_string: 'Leptogenys capensis' }
    let(:homonym) { create :species, :homonym, name_string: 'Leptogenys brevinoda', homonym_replaced_by: replacement }

    it 'taxon_status: saves status, current taxon and replacement together, after the name' do
      name = ['L', 'taxon_name', homonym.id, 'Leptogenys brevinoda', 'name', 'Leptogenys brevinoda', 'Leptogenys brevinodis']
      status = [['status', 'homonym', 'synonym'], ['homonym_replaced_by_id', replacement.id, ''], ['current_taxon_id', '', senior.id]]
        .map { |change| ['L', 'taxon_status', homonym.id, 'Leptogenys brevinodis', *change] }
      expect(run('write', [name] + status.first(1))).to match(/^  (held|error) L/)
      expect(homonym.reload).to have_attributes(status: 'homonym', name_cache: 'Leptogenys brevinoda')

      expect(run('check', [name] + status)).to include "  would_write detail #{homonym.id}: now synonym, current taxon Leptogenys intermedia"
      expect(homonym.reload.status).to eq 'homonym'
      expect(run('write', [name] + status)).to match(/^  written L/)
      expect(homonym.reload).to have_attributes(status: 'synonym', homonym_replaced_by: nil, current_taxon: senior,
        name_cache: 'Leptogenys brevinodis')
    end

    it 'history_item: changes type, reference and pages of one item together' do
      item = create :history_item, :replacement_name_for, protonym: replacement.protonym, object_taxon: homonym
      ref = create :article_reference
      label = replacement.protonym.name.name
      rows = [['type', 'ReplacementNameFor', 'UnnecessaryReplacementNameFor'], ['reference_id', '', ref.id], ['pages', '', '360']]
        .map { |change| ['H', 'history_item', item.id, label, *change] }
      out = run('write', rows)
      expect(out).to match(/^  written H/)
      expect(out).to match(/^  written detail #{item.id}: now reads: Unnecessary replacement name for .*360/)
      expect(HistoryItem.find(item.id)).to have_attributes(type: 'UnnecessaryReplacementNameFor', reference_id: ref.id, pages: '360')
      expect(run('write', rows)).to include 'type is "UnnecessaryReplacementNameFor", not "ReplacementNameFor"'
    end

    it 'history_item_create: adds items at the position given or last, and none twice' do
      protonym = homonym.protonym
      first = create :history_item, :taxt, protonym: protonym
      ref = create :article_reference
      label = protonym.name.name
      synonymy = { object_protonym_id: senior.protonym_id, reference_id: ref.id, pages: '289' }.to_json
      rows = [['C', 'history_item_create', protonym.id, label, 'Taxt', '', { taxt: '[A note.]', position: 1 }.to_json],
              ['C', 'history_item_create', protonym.id, label, 'JuniorSynonymOf', '', synonymy]]
      expect(run('check', rows)).to match(/^  would_write detail #{protonym.id}: created item .* at position 1: \[A note\.\] \| created item/)
      expect(protonym.history_items.reload.to_a).to eq [first]
      expect(run('write', rows)).to match(/^  written C/)
      items = protonym.history_items.reload.sort_by(&:position)
      expect(items.map { |i| [i.position, i.type] }).to eq [[1, 'Taxt'], [2, 'Taxt'], [3, 'JuniorSynonymOf']]
      expect(items.second).to eq first
      expect(items.last).to have_attributes(object_protonym_id: senior.protonym_id, reference_id: ref.id, pages: '289')
      expect(run('write', rows.last(1))).to include 'an identical JuniorSynonymOf item exists'
      expect(run('write', [rows.first[0..5] + ['{"rank":"x"}']])).to include 'new must be a JSON object'
      expect(protonym.history_items.reload.size).to eq 3
    end
  end

  describe 'structured homonymy items (22 Dec 2026)' do
    let(:senior) { create :species, name_string: 'Leptogenys sulcinoda' }
    let(:taxon) { create :species, name_string: 'Leptogenys sulcinodis', unresolved_homonym: true }
    let(:label) { taxon.protonym.name.name }
    let(:item) { create :history_item, :junior_secondary_homonym_of, protonym: taxon.protonym, object_taxon: senior }

    def old_value hi, **change
      { type: hi.type, subtype: hi.subtype, object_protonym_id: hi.object_protonym_id, object_taxon_id: hi.object_taxon_id,
        reference_id: hi.reference_id, pages: hi.pages }.merge(change).map { |k, v| "#{k}=#{v}" }.join(';')
    end

    it 'deletes the item only when every part is as given' do
      row = ->(old) { [['S', 'history_item_delete', item.id, label, 'structured', old, '']] }
      expect(run('write', row.call(old_value(item, object_taxon_id: taxon.id)))).to include 'held'
      expect(run('check', row.call(old_value(item)))).to match(/^  would_write detail #{item.id}: deleted: .*secondary homonym/)
      expect(HistoryItem.exists?(item.id)).to eq true
      expect(run('write', row.call(old_value(item)))).to match(/^  written S/)
      expect(HistoryItem.exists?(item.id)).to eq false
    end

    it 'does not delete an item of another type' do
      other = create :history_item, :replacement_name_for, protonym: taxon.protonym, object_taxon: senior
      expect(run('write', [['S', 'history_item_delete', other.id, label, 'structured', old_value(other), '']])).to include 'is not deleted here'
      expect(HistoryItem.exists?(other.id)).to eq true
    end

    it 'clears the unresolved homonym flag and creates an unnecessary replacement name' do
      spec = { object_taxon_id: senior.id, position: 1 }.to_json
      rows = [['S', 'taxon_status', taxon.id, taxon.name_cache, 'unresolved_homonym', 'true', 'false'],
              ['S', 'history_item_create', taxon.protonym_id, label, 'UnnecessaryReplacementNameFor', '', spec]]
      expect(run('write', rows)).to match(/^  written S/)
      expect(taxon.reload.unresolved_homonym).to eq false
      expect(taxon.protonym.history_items.reload.first).to have_attributes(type: 'UnnecessaryReplacementNameFor', object_taxon_id: senior.id)
      expect(run('write', rows.last(1))).to include 'an identical UnnecessaryReplacementNameFor item exists'
    end
  end

  it 'rewords the item and deletes the duplicate record (existing kinds)' do
    kept = create :species, :original_combination
    copy = create :species, :unavailable_misspelling, protonym: kept.protonym, current_taxon: kept
    item = create :history_item, :taxt, taxt: "[Also described as new, {tax #{copy.id}}.]", protonym: kept.protonym
    rows = [['T', 'history_item_taxt', item.id, kept.protonym.name.name, 'taxt', item.taxt, '[Also described as new.]'],
            ['T', 'taxon_delete', copy.id, copy.name_cache, 'status', 'unavailable misspelling', '']]
    expect(run('write', rows)).to match(/^  written T/)
    expect(Taxon.exists?(copy.id)).to eq false
  end
end
