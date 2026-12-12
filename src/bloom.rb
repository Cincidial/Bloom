# frozen_string_literal: true

################### Switch to false when testing other stuff, because this takes some time to run
run_img_cmds = true
###################

MAGICK_CONFIG = 'MAGICK_CONFIGURE_PATH="image_magick_config/"' # This is relative to the caller

require 'securerandom'
require 'json'
require_relative 'schema'
require_relative 'repo'
require_relative 'pbs'
require_relative 'rxdata'
require_relative 'atlas'
require_relative 'constants'

usage_message = "Run with arguments: <path to the game repo> <output path (a 'BloomArtifacts' folder will be made here. No argument assumes the current directory)>"
abort(usage_message) if ARGV.empty?

repo_path = ARGV[0]
rxdata_path = "#{repo_path}/Data/*.rxdata"

output_directory_path = ARGV[1].nil? || ARGV[1].empty? ? './BloomArtifacts' : "#{ARGV[1]}/BloomArtifacts"
`rm -rf #{output_directory_path} && mkdir -p #{output_directory_path}`

build_dir = './build'
`rm -rf #{build_dir} && mkdir -p #{build_dir}`

### Process hardcoded repo data
repo_data = Repo.build_repo

### Process rxdata files
marshal_data = RxData.marshal_all(rxdata_path)

### Process pbs files
pbs_data = Pbs.build_pbs("#{repo_path}/PBS/", marshal_data, repo_data)

### Build Sprite atlases
atlas_metadata_hash = {}
if run_img_cmds
  sprite_atlas_build_data = { # Anything with {---} will be replaced by the appropriate value
    Icon: {
      repo_path: ['Graphics/Pokemon/Icons'],
      path: "#{build_dir}/icons",
      clean_cmd: ['-crop {w}x{h}+0+0 +repage'],
      w: 64,
      h: 64
    },
    Front: {
      repo_path: ['Graphics/Pokemon/Front'],
      path: "#{build_dir}/fronts",
      clean_cmd: ['-resize {w}x{h} +repage'],
      w: 160,
      h: 160
    },
    Item: {
      repo_path: ['Graphics/Items'],
      path: "#{build_dir}/items",
      clean_cmd: ['-resize {w}x{h} +repage -background none -gravity center -extent {w}x{h}'],
      w: 48,
      h: 48
    },
    Trainer: {
      repo_path: ['Graphics/Trainers'],
      path: "#{build_dir}/trainers",
      clean_cmd: ['-resize {w}x{h} +repage'],
      w: 160,
      h: 160
    },
    Overworld: {
      repo_path: ['Graphics/Characters', 'Graphics/Characters/Followers'],
      path: "#{build_dir}/overworld",
      clean_cmd: ['-resize 256x256 -crop {w}x{h}+0+0 +repage', '-resize 256x256 -crop {w}x{h}+0+0 +repage'],
      w: 64,
      h: 256 # Take the first vertical column so that we can use the directional sprites
    },
    MoveCategory: {
      path: "#{build_dir}/move_categories",
      clean_cmd: ["cp -r ./global_imgs/move_categories/ #{build_dir}/"],
      w: 59,
      h: 39
    },
    Type: {
      path: "#{build_dir}/types",
      clean_cmd: ["#{MAGICK_CONFIG} mogrify -path #{build_dir}/types -format png -resize {w}x{h} -background none ./global_imgs/types/pokemon-type-icons-main/icons/*.svg"],
      w: 128,
      h: 128
    },
    Tileset: {
      path: "#{build_dir}/tiles",
      files: marshal_data[:UsedTilesetFiles],
      clean_cmd: ["#{MAGICK_CONFIG} magick #{repo_path}/Graphics/Tilesets/{infile}.png -crop {w}x{h} +repage +adjoin -scene #{RxData::NORMAL_TILE_ID_START} \"#{build_dir}/tiles/{outprefix}_%d.png\""],
      w: 32,
      h: 32
    }
  }

  # Initial cleanup of images
  pids = []
  sprite_atlas_build_data.each_value do |data|
    `mkdir -p #{data[:path]}`
    data[:clean_cmd].each_with_index do |cmd, i|
      full_cmd = cmd
      if data.key?(:repo_path)
        repo_sub_path = data[:repo_path][i]
        full_cmd = "#{MAGICK_CONFIG} mogrify -path #{data[:path]} #{cmd} #{repo_path}/#{repo_sub_path}/*.png"
      end

      full_cmd = full_cmd.gsub('{w}', data[:w].to_s)
      full_cmd = full_cmd.gsub('{h}', data[:h].to_s)

      cmds_to_run = []
      if data.key?(:files)
        data[:files].each do |file|
          cmds_to_run.push(full_cmd.gsub('{infile}', file[:InputFile]).gsub('{outprefix}', file[:OutputPrefix]))
        end
      else
        cmds_to_run.push(full_cmd)
      end

      cmds_to_run.each do |cmd_to_run|
        pids << fork do
          exec(cmd_to_run)
        end
      end
    end
  end
  pids.each { |pid| Process.wait(pid) }

  # Delete unused tiles before creating the atlas
  all_tile_files = Dir.entries(sprite_atlas_build_data[:Tileset][:path])
  tile_files_to_delete = all_tile_files.select do |x|
    next if ['.', '..'].include?(x)

    tileset_id, tile_id = x.delete_suffix('.png').split('_').map(&:to_i)
    !marshal_data[:UsedTiles].key?(tileset_id) || !marshal_data[:UsedTiles][tileset_id].key?(tile_id)
  end
  tile_files_to_delete_paths = tile_files_to_delete.map { |f| File.join(sprite_atlas_build_data[:Tileset][:path], f) }
  File.delete(*tile_files_to_delete_paths)

  # Build the sprite atlas
  sprite_atlas_output = "#{output_directory_path}/sprite_atlas#{SecureRandom.uuid}.png"
  atlas_metadata_hash[:SpriteAtlas] = build_atlas(sprite_atlas_output, build_dir, sprite_atlas_build_data)
end

### Finalize the JSON output
json = {
  PBS: pbs_data
}
schema = Schema.build_schema(json)
json[:PBS] = Pbs.transform_many_type_values_to_array(pbs_data, schema[:PBS])
json[:Schema] = Schema.build_schema(json)

# Write stuff that shouldn't be in the schema
json[:RxData] = {
  Huffman: marshal_data[:Huffman],
  TileStackTerrainTags: marshal_data[:TileStackTerrainTags],
  Maps: marshal_data[:Maps]
}
json[:Atlas] = atlas_metadata_hash
json[:Constants] = Constants.map_constants(repo_path)
json[:DataVersion] = SecureRandom.uuid

File.write("#{output_directory_path}/data.json", JSON.generate(json))
