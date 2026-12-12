# frozen_string_literal: true

require 'eidolon'

# Module for handling the RxData files
module RxData
  NORMAL_TILE_ID_START = 384 # In this version, normal tiles start at this id, in the atlas though they start at the top left (tile 0)

  def self.marshal_all(rxdata_path)
    Eidolon.build('RGSS') unless Eidolon.built?

    map_info = {}
    tilesets = {}
    maps = {}
    used_tiles = {} # Tiles to be used in the sprite atlas
    tilestack_freq = {} # For frequency analysis for the huffman
    tilestack_terrain_tags = {} # Mapping of tileset and stack to the terrain tag based on tile priority top>mid>bot
    Dir.glob(rxdata_path) do |path|
      filename = File.basename(path, '.*')
      map_id = filename[-3..].to_i

      next unless map_id.positive? || filename.include?('MapInfos') || filename.include?('Tilesets')

      data = File.open(path, 'rb') { |data| Marshal.load(data) } # rubocop:disable Security/MarshalLoad
      map_info = parse_mapinfos(data) if filename.include?('MapInfos')
      tilesets = parse_tilesets(data) if filename.include?('Tilesets')
      maps[map_id] = parse_map(data, used_tiles, tilestack_freq, tilestack_terrain_tags) if map_id.positive?
    end

    maps.each do |k, v|
      v.merge!(map_info[k])
    end

    # Huffman encode tilestack [x,y,z] values to save a bunch of space in the json
    stack_to_huffman = {}
    tile_key_alphabet = [('A'..'Z'), ('a'..'z'), ('0'..'9')].flat_map(&:to_a)
    tile_key_counters = [0, -1, -1] # At 62x62x62 possibilities we far exceed our current number of combos (that we see)
    tilestack_freq.sort_by { |_, v| v }.reverse_each do |k, _|
      first = tile_key_alphabet[tile_key_counters[0]]
      second = tile_key_counters[1] >= 0 ? tile_key_alphabet[tile_key_counters[1]] : ''
      third = tile_key_counters[2] >= 0 ? tile_key_alphabet[tile_key_counters[2]] : ''

      stack_to_huffman[k] = [first, second, third].join

      tile_key_counters[0] += 1
      if tile_key_counters[0] >= tile_key_alphabet.count
        tile_key_counters[0] = 0
        tile_key_counters[1] += 1
      end
      if tile_key_counters[1] >= tile_key_alphabet.count
        tile_key_counters[1] = 0
        tile_key_counters[2] += 1
      end
      if tile_key_counters[2] >= tile_key_alphabet.count
        puts 'Error - Run out of keys for map layer encoding'
        exit!(false)
      end
    end

    # Apply the Huffman encoding
    maps.each_value do |v|
      v[:Tiles].each do |col|
        (0...col.count).each do |i|
          col[i] = stack_to_huffman[col[i]]
        end
      end
    end

    tilestack_terrain_tags.each do |tileset_id, v|
      tileset = tilesets[tileset_id]
      v.keys.each do |k|
        bot, mid, top = k.split(',').map(&:to_i)
        huffman_key = stack_to_huffman[k]

        v[huffman_key] = tileset.terrain_tags[bot - RxData::NORMAL_TILE_ID_START] if tileset.terrain_tags[bot - RxData::NORMAL_TILE_ID_START]&.positive?
        v[huffman_key] = tileset.terrain_tags[mid - RxData::NORMAL_TILE_ID_START] if tileset.terrain_tags[mid - RxData::NORMAL_TILE_ID_START]&.positive?
        v[huffman_key] = tileset.terrain_tags[top - RxData::NORMAL_TILE_ID_START] if tileset.terrain_tags[top - RxData::NORMAL_TILE_ID_START]&.positive?

        v.delete(k)
      end
    end

    {
      UsedTilesetFiles: used_tiles.keys.map { |k| { InputFile: tilesets[k]&.tileset_name, OutputPrefix: k.to_s } }.reject { |item| item[:InputFile].nil? || item[:InputFile].empty? },
      UsedTiles: used_tiles, # Tiles that should be mapped into the sprite atlas. [tilesetid][key] Img = (generate so the first index is = 384, thus = k), Key = k
      Huffman: stack_to_huffman.invert, # Maps huffman key to the tilestack tile ids "bot,mid,top"
      TileStackTerrainTags: tilestack_terrain_tags, # Keyed by the tileset_id then by huffman, maps to terrain tag for that stack in that tileset
      Maps: maps
    }
  end

  private_class_method def self.parse_mapinfos(data)
    result = {}
    data.each do |k, v|
      result[k] = {
        Name: v.name,
        ListOrder: v.order,
        FromMapId: v.parent_id,
        ToMapIds: data.select { |_, x| x.parent_id == k }.keys
      }
    end
    result
  end

  private_class_method def self.parse_tilesets(data)
    result = {}
    data.each do |tileset|
      next if tileset.nil?

      result[tileset.id] = tileset
    end
    result
  end

  private_class_method def self.parse_map(file_data, used_tiles, tilestack_freq, tilestack_terrain_tags)
    result = {
      Tiles: [], # Upon returning this is the pre-compression keys. After rxdata finishes entirely, this is the huffman encoded keys.
      TilesetId: file_data.tileset_id,
      Width: file_data.width,
      Height: file_data.height
    }

    # Process the map grid tiles
    (0...file_data.height).each do |y|
      result[:Tiles].push([])
      (0...file_data.width).each do |x|
        bottom_layer = file_data.data[x, y, 0]
        middle_layer = file_data.data[x, y, 1]
        top_layer = file_data.data[x, y, 2]

        used_tiles[file_data.tileset_id] ||= {}
        used_tiles[file_data.tileset_id][bottom_layer] = true
        used_tiles[file_data.tileset_id][middle_layer] = true
        used_tiles[file_data.tileset_id][top_layer] = true

        layers_key = [bottom_layer, middle_layer, top_layer].join(',')
        tilestack_freq[layers_key] ||= 0
        tilestack_freq[layers_key] += 1

        tilestack_terrain_tags[file_data.tileset_id] ||= {}
        tilestack_terrain_tags[file_data.tileset_id][layers_key] ||= 0 # We don't have the tilesets yet, so process later

        result[:Tiles].last.push(layers_key)
      end
    end

    result
  end
end
