# frozen_string_literal: true

# Data that comes directly from the repo and is hardcoded here
# (ie unlike the constants file which can be regenerated with a different value, this needs a manual edit)
module Repo
  def self.build_repo
    {
      BagSlots: [
        {},
        { IsOverworld: true },
        { IsMedicine: true },
        { IsCandy: true },
        { IsEvolution: true },
        { IsTM: true },
        { IsOverworld: true },
        { IsOverworld: true },
        { IsOverworld: true },
        { IsBerry: true, IsHeld: true },
        { IsGem: true, IsHeld: true },
        { IsHerb: true, IsHeld: true },
        { IsClothing: true, IsHeld: true },
        { IsHeld: true },
        { IsPokeball: true },
        { CanSell: true },
        { CanTrade: true }
      ],

      # MANUAL STEP: Encounter tiles are mapped via their terrarin tags, which are further mapped to the string ID the PBS data uses
      #   - Terrain tag id to first mapping string: https://github.com/Pokemon-Tectonic-Team/Pokemon-Tectonic-Content/blob/17ab40cb718188ec6d10b34a1b07c929ec7dd1a0/Plugins/Chasm%20Game%20Data/Static%20Data/TerrainTag.rb
      #   - Mapping string to PBS: https://github.com/Pokemon-Tectonic-Team/Pokemon-Tectonic-Content/blob/17ab40cb718188ec6d10b34a1b07c929ec7dd1a0/Plugins/Chasm%20Other/WildPokemon/EncounterChecks.rb#L200
      EncounterTileTerrainMap: {
        2 => 'Land', # Grass
        10 => 'LandTall', # Tall Grass
        17 => 'Mud', # Mud
        18 => 'Puddle', # Puddle
        19 => 'LandSparse', # Sparse Grass
        20 => 'DarkCave', # Dark Cave
        21 => 'FlowerGrass', # Flowery Grass
        22 => 'FlowerGrass2', # Flowery Grass 2
        23 => 'LandTinted', # Tinted Grass
        24 => 'SewerFloor', # Sewer Floor
        25 => 'SewerWater', # Sewer Water
        28 => 'FishingContest', # Fishing Contest
        33 => 'ActiveWater', # Active Water
        34 => 'Cloud', # Dark Cloud
        44 => 'WaterGrass' # Water Grass
      }
    }
  end
end
