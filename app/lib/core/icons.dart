import 'package:material_ui/material_ui.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

/// All icons in one place (Phosphor: bold for UI, fill for markers).
class Ic {
  static const report = PhosphorIconsBold.siren;
  static const route = PhosphorIconsBold.path;
  static const search = PhosphorIconsBold.magnifyingGlass;
  static const user = PhosphorIconsBold.user;
  static const settings = PhosphorIconsBold.gearSix;
  static const signIn = PhosphorIconsBold.signIn;
  static const signOut = PhosphorIconsBold.signOut;
  static const camera = PhosphorIconsBold.camera;
  static const image = PhosphorIconsBold.image;
  static const pin = PhosphorIconsFill.mapPin;
  static const locate = PhosphorIconsBold.crosshair;
  static const swap = PhosphorIconsBold.arrowsDownUp;
  static const close = PhosphorIconsBold.x;
  static const back = PhosphorIconsBold.arrowLeft;
  static const next = PhosphorIconsBold.caretRight;
  static const send = PhosphorIconsBold.paperPlaneRight;
  static const check = PhosphorIconsFill.checkCircle;
  static const reject = PhosphorIconsBold.xCircle;
  static const clock = PhosphorIconsBold.clock;
  static const list = PhosphorIconsBold.listBullets;
  static const live = PhosphorIconsBold.broadcast;
  static const offline = PhosphorIconsBold.wifiSlash;
  static const refresh = PhosphorIconsBold.arrowsClockwise;
  static const map = PhosphorIconsBold.mapTrifold;
  static const units = PhosphorIconsBold.truck;
  static const roads = PhosphorIconsBold.roadHorizon;
  static const analytics = PhosphorIconsBold.chartBar;
  static const download = PhosphorIconsBold.downloadSimple;
  static const plus = PhosphorIconsBold.plus;
  static const edit = PhosphorIconsBold.notePencil;
  static const trash = PhosphorIconsBold.trash;
  static const merge = PhosphorIconsBold.gitMerge;
  static const verify = PhosphorIconsBold.sealCheck;
  static const recall = PhosphorIconsBold.arrowUUpLeft;
  static const navigate = PhosphorIconsBold.navigationArrow;
  static const hospital = PhosphorIconsFill.hospital;
  static const fireStation = PhosphorIconsFill.fireTruck;
  static const police = PhosphorIconsFill.shieldCheck;
  static const info = PhosphorIconsBold.info;
  static const warning = PhosphorIconsBold.warning;
  static const people = PhosphorIconsBold.users;
  static const flag = PhosphorIconsFill.flag;
  static const timer = PhosphorIconsBold.timer;
  static const dispatcher = PhosphorIconsBold.headset;
  static const responder = PhosphorIconsBold.fireTruck;
  static const citizen = PhosphorIconsBold.user;
  static const shield = PhosphorIconsBold.shieldCheck;
  static const note = PhosphorIconsBold.chatCircleText;
  static const arrive = PhosphorIconsFill.flagCheckered;
  static const phone = PhosphorIconsBold.phone;
  static const lock = PhosphorIconsBold.lockSimple;
  static const eye = PhosphorIconsBold.eye;
  static const eyeSlash = PhosphorIconsBold.eyeSlash;
  static const layers = PhosphorIconsBold.stack;
  static const caretDown = PhosphorIconsBold.caretDown;
  static const caretUp = PhosphorIconsBold.caretUp;
  static const pulse = PhosphorIconsBold.pulse;
  static const lightning = PhosphorIconsBold.lightning;

  static IconData category(String? category, {bool filled = false}) => switch (category) {
    'FIRE' => filled ? PhosphorIconsFill.fire : PhosphorIconsBold.fire,
    'FLOOD' => filled ? PhosphorIconsFill.waves : PhosphorIconsBold.waves,
    'ACCIDENT' => filled ? PhosphorIconsFill.carProfile : PhosphorIconsBold.carProfile,
    'MEDICAL' => filled ? PhosphorIconsFill.firstAid : PhosphorIconsBold.firstAid,
    'COLLAPSE' => filled ? PhosphorIconsFill.buildings : PhosphorIconsBold.buildings,
    'ROADBLOCK' => filled ? PhosphorIconsFill.barricade : PhosphorIconsBold.barricade,
    _ => filled ? PhosphorIconsFill.warning : PhosphorIconsBold.warning,
  };

  static IconData mode(String mode) => switch (mode) {
    'WALK' => PhosphorIconsBold.personSimpleWalk,
    'RICKSHAW_BIKE' => PhosphorIconsBold.bicycle,
    'BUS' => PhosphorIconsBold.bus,
    _ => PhosphorIconsBold.car,
  };

  static IconData unit(String? type) => switch (type) {
    'AMBULANCE' => PhosphorIconsFill.ambulance,
    'FIRE_ENGINE' => PhosphorIconsFill.fireTruck,
    'RESCUE_SQUAD' => PhosphorIconsFill.lifebuoy,
    _ => PhosphorIconsFill.users,
  };

  static IconData road(String? status) => switch (status) {
    'BLOCKED' => PhosphorIconsBold.barricade,
    'PARTIAL' => PhosphorIconsBold.trafficCone,
    _ => PhosphorIconsBold.roadHorizon,
  };

  static IconData maneuver(String m) => switch (m) {
    'depart' => PhosphorIconsBold.navigationArrow,
    'left' || 'sharp_left' => PhosphorIconsBold.arrowBendUpLeft,
    'right' || 'sharp_right' => PhosphorIconsBold.arrowBendUpRight,
    'slight_left' => PhosphorIconsBold.arrowElbowUpLeft,
    'slight_right' => PhosphorIconsBold.arrowElbowUpRight,
    'uturn' => PhosphorIconsBold.arrowUUpLeft,
    'arrive' => PhosphorIconsFill.flagCheckered,
    _ => PhosphorIconsBold.arrowUp,
  };

  static IconData place(String kind) => switch (kind) {
    'hospital' => PhosphorIconsBold.hospital,
    'fire_station' => PhosphorIconsBold.fireTruck,
    'police' => PhosphorIconsBold.shieldCheck,
    'station' || 'bus_station' => PhosphorIconsBold.train,
    'aerodrome' => PhosphorIconsBold.airplaneTilt,
    'university' => PhosphorIconsBold.graduationCap,
    'street' => PhosphorIconsBold.roadHorizon,
    _ => PhosphorIconsBold.mapPinArea,
  };
}
