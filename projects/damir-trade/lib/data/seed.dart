import '../logic/checklist.dart';

const String grpStructure = 'Структура HTF';
const String grpEntry = 'Зона и вход';
const String grpPsychology = 'Психология';

/// Чек-лист по умолчанию: 3 группы, 8 пунктов.
const List<ChecklistItem> defaultChecklist = [
  ChecklistItem(text: 'HTF: BOS / CHoCH определён', group: grpStructure),
  ChecklistItem(text: 'Ликвидность отмечена', group: grpStructure),
  ChecklistItem(text: 'Зона отмечена', group: grpStructure),
  ChecklistItem(text: 'Цена в зоне (OB/FVG/BB/IFVG)', group: grpEntry),
  ChecklistItem(text: 'CHoCH на младшем ТФ', group: grpEntry),
  ChecklistItem(text: 'Вход по тренду', group: grpEntry),
  ChecklistItem(text: 'Не на эмоциях', group: grpPsychology),
  ChecklistItem(text: 'Не по чуйке и не по догадке', group: grpPsychology),
];

/// Границы сессий по умолчанию (UTC+5).
const Map<String, String> defaultSessionSettings = {
  'asia_start': '05:00',
  'asia_end': '12:00',
  'london_start': '12:00',
  'london_end': '17:00',
  'ny_start': '17:00',
  'ny_end': '02:00',
};
