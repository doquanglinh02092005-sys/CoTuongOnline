import '../models/chess_models.dart';
import 'advisor_move_rule.dart';
import 'cannon_move_rule.dart';
import 'chariot_move_rule.dart';
import 'elephant_move_rule.dart';
import 'general_move_rule.dart';
import 'horse_move_rule.dart';
import 'piece_move_rule.dart';
import 'soldier_move_rule.dart';

class PieceRuleRegistry {
  final Map<PieceType, PieceMoveRule> _rules = {};

  PieceRuleRegistry({Iterable<PieceMoveRule>? initialRules}) {
    if (initialRules != null) {
      for (final rule in initialRules) {
        register(rule);
      }
    }
  }

  factory PieceRuleRegistry.assignedDefaults() {
    return PieceRuleRegistry(
      initialRules: const [
        GeneralMoveRule(),
        AdvisorMoveRule(),
        ElephantMoveRule(),
        HorseMoveRule(),
        ChariotMoveRule(),
        CannonMoveRule(),
        SoldierMoveRule(),
      ],
    );
  }

  void register(PieceMoveRule rule) {
    _rules[rule.pieceType] = rule;
  }

  PieceMoveRule? ruleFor(PieceType type) => _rules[type];

  bool hasRule(PieceType type) => _rules.containsKey(type);

  Set<PieceType> get registeredTypes => Set<PieceType>.unmodifiable(_rules.keys);
}
