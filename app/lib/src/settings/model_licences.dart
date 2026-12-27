import 'package:flutter/foundation.dart';

/// Adds to the page of licences what is not a Dart package: the AI models,
/// which the phone downloads, and the picture that the test report checks
/// them with.
void addModelLicences() => LicenseRegistry.addLicense(
  () => Stream.fromIterable(const [
    LicenseEntryWithLineBreaks(
      ['SigLIP 2 (search by description)'],
      'By Google, under the Apache License, Version 2.0.\n\n'
      'https://huggingface.co/google/siglip2-base-patch16-224\n\n'
      'https://www.apache.org/licenses/LICENSE-2.0',
    ),
    LicenseEntryWithLineBreaks(
      ['YuNet (finding faces)'],
      'By Shiqi Yu, from the OpenCV Zoo, under the MIT License.\n\n'
      'https://github.com/opencv/opencv_zoo/tree/main/models/'
      'face_detection_yunet',
    ),
    LicenseEntryWithLineBreaks(
      ['SFace (telling faces apart)'],
      'From the OpenCV Zoo, under the Apache License, Version 2.0.\n\n'
      'https://github.com/opencv/opencv_zoo/tree/main/models/'
      'face_recognition_sface\n\n'
      'https://www.apache.org/licenses/LICENSE-2.0',
    ),
    LicenseEntryWithLineBreaks(
      ['Portrait in the test report'],
      'A photo by NASA, in the public domain.',
    ),
  ]),
);
