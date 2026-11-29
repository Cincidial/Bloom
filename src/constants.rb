# frozen_string_literal: true

require 'prism'

# Module for handling the extraction of constants from the files
module Constants
  def self.map_constants(repo_path)
    generating_wild_pokemon_constants = extract_constants("#{repo_path}/Plugins/Chasm Other/WildPokemon/GeneratingWildPokemon.rb")

    {
      WildItemChance: {
        Common: generating_wild_pokemon_constants[:WILD_ITEM_CHANCE_COMMON],
        Uncommon: generating_wild_pokemon_constants[:WILD_ITEM_CHANCE_UNCOMMON],
        Rare: generating_wild_pokemon_constants[:WILD_ITEM_CHANCE_RARE]
      }
    }
  end

  private_class_method def self.extract_constants(path)
    result = Prism.parse_file(path)
    constants = {}

    extract_from_node(result.value, constants)
    constants
  end

  private_class_method def self.extract_from_node(node, constants)
    return unless node.respond_to?(:child_nodes)

    constants[node.name] = evaluate_literal(node.value) if node.is_a?(Prism::ConstantWriteNode)
    node.child_nodes.compact.each { |child| extract_from_node(child, constants) }
  end

  private_class_method def self.evaluate_literal(node)
    case node
    when Prism::StringNode  then node.unescaped
    when Prism::SymbolNode  then node.unescaped.to_sym
    when Prism::IntegerNode then node.value
    when Prism::FloatNode   then node.value
    when Prism::TrueNode    then true
    when Prism::FalseNode   then false
    when Prism::NilNode     then nil
    when Prism::ArrayNode   then node.elements.map { |el| evaluate_literal(el) }
    when Prism::HashNode
      node.elements.each_with_object({}) do |assoc, hash|
        next unless assoc.is_a?(Prism::AssocNode)

        hash[evaluate_literal(assoc.key)] = evaluate_literal(assoc.value)
      end
    else
      node.slice
    end
  end
end
