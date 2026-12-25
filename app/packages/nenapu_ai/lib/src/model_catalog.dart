/// One file of a model: where it comes from and how to check it.
class ModelFile {
  const ModelFile({
    required this.name,
    required this.url,
    required this.sha256,
    required this.bytes,
  });

  /// The name it is stored under on the device.
  final String name;
  final Uri url;

  /// Lowercase hex SHA-256 of the file's contents.
  final String sha256;
  final int bytes;
}

/// The model files this app uses, each pinned to one revision so every
/// device works with exactly the same model.
abstract final class ModelCatalog {
  /// Stored with every vector. Half and full precision image files
  /// give the same vectors and share this id; a file that gives
  /// different vectors needs a new one.
  static const modelId = 'siglip2-base-p16-224-v1';

  static const _revision = 'dedd1e35000301332db9d8d769b3c0f9d5af72ad';

  static Uri _file(String path) => Uri.parse(
    'https://huggingface.co/onnx-community/siglip2-base-patch16-224-ONNX'
    '/resolve/$_revision/$path',
  );

  /// Image model, half precision. The recommended file; whether it
  /// stays depends on its speed on a phone.
  static final image = ModelFile(
    name: 'vision_model_fp16.onnx',
    url: _file('onnx/vision_model_fp16.onnx'),
    sha256: 'a1959f7bd3993a607e48839f6d01e25b876fe76afda301b028b78eef68aabd95',
    bytes: 186039516,
  );

  /// Image model, full precision: the same vectors as [image] in a
  /// larger file. The fallback if half precision is too slow.
  static final imageFull = ModelFile(
    name: 'vision_model.onnx',
    url: _file('onnx/vision_model.onnx'),
    sha256: 'c0573e3f4140c3a7c4e9cc5912bd6b26a033b46a6a8e8af26cbea262b163bcad',
    bytes: 371807752,
  );

  /// Text model, 8-bit. Its full-precision form is 1.13 GB, too large
  /// for a phone.
  static final text = ModelFile(
    name: 'text_model_quantized.onnx',
    url: _file('onnx/text_model_quantized.onnx'),
    sha256: '3a0603d3a00c05a80a6ded4743c16aaac7b1e62cdcc7e362e7ce418659b96400',
    bytes: 283438275,
  );

  /// The SentencePiece model the text model's tokenizer reads.
  static final tokenizer = ModelFile(
    name: 'tokenizer.model',
    url: _file('tokenizer.model'),
    sha256: '61a7b147390c64585d6c3543dd6fc636906c9af3865a5548f27f31aee1d4c8e2',
    bytes: 4241003,
  );

  /// Stored with every face. The server only compares faces read by the
  /// same pair of models.
  static const faceModelId = 'yunet-2026may+sface-2021dec-v1';

  /// YuNet, which finds faces (MIT). From OpenCV Zoo, at one commit.
  static final faceFinder = ModelFile(
    name: 'face_detection_yunet_2026may.onnx',
    url: Uri.parse(
      'https://media.githubusercontent.com/media/opencv/opencv_zoo'
      '/48b10fa505aeb51fbd127fc60a5c660040e823b7'
      '/models/face_detection_yunet/face_detection_yunet_2026may.onnx',
    ),
    sha256: 'ebafce4e3c118d6554634be5c27ab333b4c047a9a8c3faf1d7cf93101c22f0f0',
    bytes: 229738,
  );

  /// SFace, which reads them (Apache 2.0).
  static final faceReader = ModelFile(
    name: 'face_recognition_sface_2021dec.onnx',
    url: Uri.parse(
      'https://huggingface.co/opencv/face_recognition_sface/resolve'
      '/3d7082438a6e4551e840c9b2bb60b71e8da4b524'
      '/face_recognition_sface_2021dec.onnx',
    ),
    sha256: '0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79',
    bytes: 38696353,
  );
}
