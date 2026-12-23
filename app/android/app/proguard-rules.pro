# ONNX Runtime's native code looks up its Java classes by name, so the
# release build must not rename or remove them. Without this the app
# aborts on the first model run ("java_class == null in GetMethodID").
-keep class ai.onnxruntime.** { *; }
