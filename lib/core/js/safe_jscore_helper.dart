import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_js/javascriptcore/jscore_bindings.dart';

/// JavaScriptCore 底层 FFI 字符串与对象解析辅助工具类
abstract final class SafeJscoreHelper {
  static String readObjectStringProperty(
    Pointer globalContext,
    Pointer objPtr,
    String name,
  ) {
    if (globalContext == nullptr || objPtr == nullptr) return '';
    final nameC = name.toNativeUtf8();
    final nameJs = jSStringCreateWithUTF8CString(nameC);
    final exceptionPtr = calloc<Pointer>()..value = nullptr;
    try {
      final propPtr =
          jSObjectGetProperty(globalContext, objPtr, nameJs, exceptionPtr);
      if (exceptionPtr.value != nullptr) return '';
      return getJsValue(globalContext, propPtr);
    } finally {
      jSStringRelease(nameJs);
      calloc.free(nameC);
      calloc.free(exceptionPtr);
    }
  }

  static String? toJsonString(Pointer globalContext, Pointer valueRef) {
    if (globalContext == nullptr || valueRef == nullptr) return null;
    if (jSValueIsNull(globalContext, valueRef) == 1 ||
        jSValueIsUndefined(globalContext, valueRef) == 1) {
      return null;
    }
    final exceptionPtr = calloc<Pointer>()..value = nullptr;
    jSValueProtect(globalContext, valueRef);
    try {
      final jsonJs =
          jSValueCreateJSONString(globalContext, valueRef, 0, exceptionPtr);
      if (exceptionPtr.value != nullptr || jsonJs == nullptr) return null;
      try {
        return jsStringRefToDart(jsonJs);
      } finally {
        jSStringRelease(jsonJs);
      }
    } finally {
      jSValueUnprotect(globalContext, valueRef);
      calloc.free(exceptionPtr);
    }
  }

  static String getJsValue(Pointer globalContext, Pointer jsValueRef) {
    if (globalContext == nullptr || jsValueRef == nullptr) {
      return 'null';
    }
    jSValueProtect(globalContext, jsValueRef);
    final exceptionPtr = calloc<Pointer>()..value = nullptr;
    try {
      if (jSValueIsNull(globalContext, jsValueRef) == 1) {
        return 'null';
      }
      if (jSValueIsUndefined(globalContext, jsValueRef) == 1) {
        return 'undefined';
      }
      final resultJsString =
          jSValueToStringCopy(globalContext, jsValueRef, exceptionPtr);
      if (exceptionPtr.value != nullptr || resultJsString == nullptr) {
        return 'null';
      }
      try {
        return jsStringRefToDart(resultJsString) ?? 'null';
      } finally {
        jSStringRelease(resultJsString);
      }
    } finally {
      jSValueUnprotect(globalContext, jsValueRef);
      calloc.free(exceptionPtr);
    }
  }

  static String? jsStringRefToDart(Pointer jsStringRef) {
    if (jsStringRef == nullptr) return null;
    final length = jSStringGetLength(jsStringRef);
    if (length <= 0) return '';
    final cStr = jSStringGetCharactersPtr(jsStringRef);
    if (cStr == nullptr) return null;
    return String.fromCharCodes(cStr.cast<Uint16>().asTypedList(length));
  }
}
