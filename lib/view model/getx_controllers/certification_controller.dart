import 'package:get/get.dart';
import '../../features/others/domain/other_item.dart';

class OtherController extends GetxController {
  RxList<bool> hovers = List<bool>.filled(otherList.length, false).obs;
  onHover(int index, bool value) {
    hovers[index] = value;
  }
}
