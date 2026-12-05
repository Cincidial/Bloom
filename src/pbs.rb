# frozen_string_literal: true

require_relative 'schema'

# Module for handling pbs data
module Pbs
  def self.build_pbs(pbs_path, marshal_data, repo_data)
    stats_keys = %w[HP Atk Def Spe SpAtk SpDef]

    result = {}
    result[:Abilities] = parse_multi_line_objects(["#{pbs_path}abilities.txt", "#{pbs_path}abilities_new.txt", "#{pbs_path}abilities_primeval.txt"]) do |ability, path|
      ability[:IsPrimeval] = true if path.include?('primeval')
    end
    result[:Achievements] = parse_multi_line_objects(["#{pbs_path}achievements.txt"])
    result[:Avatars] = parse_multi_line_objects(["#{pbs_path}avatars.txt"], %w[ID Version])
    result[:Dislikes] = parse_single_line_objects(["#{pbs_path}dislikes.txt"], %w[Key Description])
    result[:Likes] = parse_single_line_objects(["#{pbs_path}dislikes.txt"], %w[Key Description])
    result[:Traits] = parse_single_line_objects(["#{pbs_path}traits.txt"], %w[Key Description])
    result[:Moves] = parse_multi_line_objects(["#{pbs_path}moves.txt", "#{pbs_path}moves_new.txt", "#{pbs_path}moves_primeval.txt"]) do |move, path|
      move[:IsPrimeval] = true if path.include?('primeval')
    end
    result[:Items] = parse_multi_line_objects(["#{pbs_path}items.txt", "#{pbs_path}items_machine.txt", "#{pbs_path}items_super.txt"]) do |item, path|
      item[:IsSuper] = true if path.include?('super')
      item.merge!(repo_data[:BagSlots][item['Pocket']]) if item.key?('Pocket')
      item[:SpriteID] = item.key?(:IsTM) && result[:Moves][item['Move']] ? "machine_#{result[:Moves][item['Move']]['Type']}" : item[:Key]
    end
    result[:Tribes] = parse_single_line_objects(["#{pbs_path}tribes.txt"], %w[Key Count Name Description]) do |tribe, _|
      tribe['Description'] = tribe['Description'].gsub(/\A"|"\Z/, '')
    end
    result[:Types] = parse_multi_line_objects(["#{pbs_path}types.txt"])
    pokemon = result[:Pokemon] = parse_multi_line_objects(["#{pbs_path}pokemon.txt"]) do |mon|
      mon['BaseStats'] = mon['BaseStats'].map.with_index { |x, i| [stats_keys[i], x] }.to_h
      parse_and_set_multi_obj_comma_list(mon, 'Moves', %w[Lvl ID])
      parse_and_set_multi_obj_comma_list(mon, 'Evolutions', %w[Pokemon Method Value])

      if mon.key?('Moves')
        upon_evo_moves = mon['Moves'].select { |x| x['Lvl'].zero? }
        mon['Moves'] = mon['Moves'].select { |x| x['Lvl'].positive? }
        mon['UponEvoMoves'] = upon_evo_moves.map { |x| x['ID'] }
      end
    end
    result[:PokemonForms] = parse_multi_line_objects(["#{pbs_path}pokemonforms.txt"], %w[ID Form])
    result[:Trainers] = parse_multi_line_objects(["#{pbs_path}trainers.txt"], %w[Type Name Version], %w[Pokemon ID Level]) do |trainer|
      next unless trainer['Pokemon']

      trainer['Pokemon'].each do |mon|
        if mon.key?('AbilityIndex')
          mon['Ability'] = pokemon[mon['ID']]['Abilities'][mon['AbilityIndex']]
          mon.delete('AbilityIndex')
        else
          mon['Ability'] = pokemon[mon['ID']]['Abilities'][0]
        end

        mon['EV'] = mon['EV'].map.with_index { |x, i| [stats_keys[i], x] }.to_h if mon.key?('EV')
      end
    end
    result[:TrainersTypes] = parse_multi_line_objects(["#{pbs_path}trainertypes.txt"])
    encounters = result[:Encounters] = parse_encounters_file("#{pbs_path}encounters.txt")

    # Post Processing
    post_process_evolutions(pokemon)
    encounters.each do |k, v|
      v[:Name] = marshal_data[:Maps][k.to_i][:Name]
    end

    result
  end

  # Transform any key that has both array and non-array values to always be arrays
  def self.transform_many_type_values_to_array(data, pbs_schema)
    data.each do |k1, v1|
      schema = pbs_schema[k1]
      v1.each_value do |v2|
        v2.each do |k3, v3|
          next unless schema[k3].is_a?(Array) && schema[k3].length > 1 # Only consider keys whose shema shows there can be multiple data types of the values
          next unless schema[k3].any? { |x| x.is_a?(Array) } && schema[k3].any? { |x| !x.is_a?(Array) } # Only consider keys whose schema show at least one type of value is an array and other is not
          next if v3.is_a?(Array) # Only process the values that are not arrays already

          v2[k3] = [v3]
        end
      end
    end

    data
  end

  # Parses files that have a [object_key] and any number of k=v below them, including repeating sub objects
  #
  # @param paths [Array of strings] - The paths to process
  # @param key_split_keys [Array of strings] - The keys (in order) to use and add to the object when splitting the [object_key]
  # @param sub_obj_kv_split [Array of strings] - The keys (in order) to use and add to a sub object when splitting its sub_obj_key=x,y,z line. sub_obj_key should be the first value in the array
  # @return [Array of objects] - The results
  private_class_method def self.parse_multi_line_objects(paths = [], key_split_keys = [], sub_obj_kv_split = [])
    sub_obj_key = sub_obj_kv_split[0] if sub_obj_kv_split.length.positive?
    results = {}

    paths.each do |path|
      obj = {}
      File.foreach(path, mode: 'r:bom|utf-8', chomp: true) do |line|
        line = line.strip
        next if line.start_with?('#')

        line = line.sub(/#.*/, '').rstrip
        if line.start_with?('[')
          if obj.key?(:Key)
            yield(obj, path) if block_given?

            results[obj[:Key]] = obj
            obj.delete(:Key)
            obj = {}
          end
          obj[:Key] = line[/\[(.*?)\]/, 1]

          key_split = obj[:Key].split(',')
          if key_split.length > 1
            key_split.each_with_index do |x, i|
              x = Integer(x) if Integer(x, exception: false)
              obj["__Key_#{key_split_keys[i]}"] = x
            end
          end
        elsif !sub_obj_key.nil? && line.start_with?(sub_obj_key)
          obj[sub_obj_key] = [] unless obj.key?(sub_obj_key)
          sub_obj = {}

          k, v = parse_kv(line)
          v.each_with_index do |x, i| # Assume the sub object line is an array split
            sub_obj[sub_obj_kv_split[i + 1]] = x
          end
          obj[k].append(sub_obj)
        else
          obj_to_add_to = obj
          obj_to_add_to = obj[sub_obj_key].last if obj.key?(sub_obj_key)

          k, v = parse_kv(line)
          obj_to_add_to[k] = v
        end
      end

      yield(obj, path) if block_given?

      results[obj[:Key]] = obj
      obj.delete(:Key)
    end

    results
  end

  # Assumes the first key in the split is the key for the object in the hash
  private_class_method def self.parse_single_line_objects(paths = [], split_keys = [])
    results = {}
    paths.each do |path|
      File.foreach(path, mode: 'r:bom|utf-8', chomp: true) do |line|
        obj = parse_single_line_obj(line, split_keys)
        yield(obj, path) if block_given?

        results[obj[split_keys[0]]] = obj
        obj.delete(split_keys[0])
      end
    end

    results
  end

  private_class_method def self.parse_encounters_file(path)
    results = {}
    obj = { Tables: [] }

    File.foreach(path, mode: 'r:bom|utf-8', chomp: true) do |line|
      next if line.start_with?('#')

      line = line.sub(/#.*/, '').rstrip
      stripped_line = line.strip
      if line.start_with?('[') # Map
        if obj.key?(:Key)
          results[obj[:Key]] = obj
          obj.delete(:Key)
          obj = { Tables: [] }
        end
        obj[:Key] = stripped_line[/\[(.*?)\]/, 1].to_i
      elsif line.start_with?('    ') # Encounter
        encounter = parse_single_line_obj(stripped_line, %w[Weight Mon_Form MinLvl MaxLvl])
        mon, form = encounter['Mon_Form'].split('_')
        encounter.delete('Mon_Form')

        encounter[:Pokemon] = mon
        encounter[:Form] = form unless form.nil?
        obj[:Tables].last[:Encounters].append(encounter)
      else # Table
        table = parse_single_line_obj(stripped_line, %w[Zone Rate MinLvlCap NormalLvlCap])
        table[:Encounters] = []
        obj[:Tables].append(table)
      end
    end

    results[obj[:Key]] = obj
    obj.delete(:Key)
    results
  end

  # Split values beyond the keys length are assumed a string that included commas and was split, thus it's appended to the last key
  private_class_method def self.parse_single_line_obj(line, split_keys)
    split = line.split(',')
    obj = {}

    split.each_with_index do |x, i|
      if i >= split_keys.length
        obj[split_keys[split_keys.length - 1]] += ",#{x}" # Append the value without conversion as we have no idea what the split means anymore
      else
        obj[split_keys[i]] = cast_value(x)
      end
    end
    obj
  end

  private_class_method def self.parse_and_set_multi_obj_comma_list(obj, key, split_keys)
    return unless obj.key?(key)

    arr = obj[key]
    obj_based = []
    i = 0
    while i < arr.length
      sub_obj = {}
      split_keys.each_with_index do |sk, ski|
        sub_obj[sk] = arr[i + ski]
      end
      obj_based.append(sub_obj)
      i += split_keys.length
    end

    obj[key] = obj_based
  end

  private_class_method def self.parse_kv(str)
    split = str.split('=')
    id = split[0].strip
    value = split[1].strip

    [id, cast_value(value)]
  end

  private_class_method def self.cast_value(value)
    if Integer(value, exception: false) # Pure integer value, convert it
      return Integer(value)
    elsif Float(value, exception: false) # Pure float value, convert it
      return Float(value)
    elsif !value.match?(/\s/) && value.include?(',') # Must be an array, descriptions with a ',' have whitespace
      return value.split(',').map do |x| # Convert integer elements to actual int values instead of string within the array
        if Integer(x, exception: false)
          Integer(x)
        else
          x
        end
      end
    end

    value
  end

  private_class_method def self.post_process_evolutions(pokemon)
    # The final pokemon will have nothing to evolve into, so we can work backwards from there (ensures the list generates no matter the pokedex order)
    # Only need to track the prevo on every mon, so that it can referenced and the tree built from there as needed
    pokemon_with_evos = pokemon.select { |_, v| v.key?('Evolutions') }
    pokemon.each_key do |mon|
      prevo = pokemon_with_evos.select { |_, v| v['Evolutions'].count { |x| x['Pokemon'] == mon }.positive? }.keys
      next if prevo.empty?

      pokemon[mon][:Prevo] = prevo[0]
    end

    copy_closest_valid_prevo = lambda { |key|
      pokemon.each_value do |v|
        v[key] ||= []
        next unless v[key].empty?

        prevo = pokemon[v[:Prevo]]
        while prevo
          if prevo[key]
            v[key] = prevo[key]
            break
          end
          prevo = pokemon[prevo[:Prevo]]
        end
      end
    }
    copy_closest_valid_prevo.call('Moves')
    copy_closest_valid_prevo.call('LineMoves')
    copy_closest_valid_prevo.call('Tribes')
  end
end
