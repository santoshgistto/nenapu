/// On-device AI for Nenapu: turns pictures and text into vectors.
///
/// This package knows nothing about Nenapu's server, accounts or
/// backup. Bytes or text go in, vectors come out.
library;

export 'src/embedder.dart' show Embedder;
export 'src/face_geometry.dart' show Rect4, facePictures, readEdge;
export 'src/face_reader.dart'
    show FaceReader, FaceTimes, FoundFace, OnnxFaceReader, faceVectorLength;
export 'src/image_input.dart' show NotAPicture, imageInput, imageInputLength;
export 'src/image_model.dart' show SiglipImageModel;
export 'src/model_catalog.dart' show ModelCatalog, ModelFile;
export 'src/model_store.dart'
    show ModelCheckFailed, ModelDownloadFailed, ModelStore;
export 'src/onnx_embedder.dart' show OnnxEmbedder, SiglipTextModel;
export 'src/vector_codec.dart' show encodeVector, vectorLength;
export 'src/sentencepiece.dart' show SentencePieceBpe, siglipInput;
export 'src/vector_math.dart' show cosine, normalized;
