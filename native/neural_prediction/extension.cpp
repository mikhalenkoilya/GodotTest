// Godot 4.8 C ABI. Regenerate the header with --dump-gdextension-interface.
// No Godot headers, handles or data layouts enter the standalone predictor.
#include "gdextension_interface.h"
#include "predictor.hpp"
#include "battle_grid.hpp"

#include <algorithm>
#include <limits>

#include <cmath>
#include <memory>
#include <mutex>
#include <new>
#include <utility>

namespace {
constexpr auto DOUBLES = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
constexpr auto FLOATS = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
constexpr auto INTS = GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;
constexpr auto INT = GDEXTENSION_VARIANT_TYPE_INT;
constexpr auto BOOL = GDEXTENSION_VARIANT_TYPE_BOOL;
constexpr auto FLOAT = GDEXTENSION_VARIANT_TYPE_FLOAT;
constexpr auto SCENE = GDEXTENSION_INITIALIZATION_SCENE;

GDExtensionInterfaceGetProcAddress lookup;
#define API(type, name) reinterpret_cast<GDExtensionInterface##type>(lookup(name))
GDExtensionInterfaceVariantGetType variant_type;
GDExtensionInterfaceVariantDestroy destroy_variant;
GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst float_data;
GDExtensionInterfacePackedInt32ArrayOperatorIndexConst int_data;
GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst double_data;
GDExtensionInterfacePackedFloat32ArrayOperatorIndex write_float;
GDExtensionInterfacePackedInt32ArrayOperatorIndex write_int;
GDExtensionInterfaceVariantConstruct construct;
GDExtensionPtrBuiltInMethod float_size, int_size, double_size, resize_int, resize_float;
GDExtensionVariantGetInternalPtrFunc internal[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX]{};
GDExtensionVariantFromTypeConstructorFunc wrap_bool, wrap_float;
GDExtensionMethodBindPtr notification;

// StringName and String occupy one pointer each in Godot 4.8's extension_api.json.
struct Name {
    std::uintptr_t storage;
    explicit Name(const char* text) {
        API(StringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars")(&storage, text, false);
    }
    ~Name() {
        API(VariantGetPtrDestructor, "variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&storage);
    }
    Name(const Name&) = delete;
};

std::size_t length(const void* packed, GDExtensionPtrBuiltInMethod size) {
    GDExtensionInt n = 0;
    size(const_cast<void*>(packed), nullptr, &n, 0);
    return static_cast<std::size_t>(n);
}

struct Instance {
    // Loaded resources can be shared by multiple search workers. Serialize
    // use of the predictor's reusable scratch buffers on the same resource.
    std::mutex lock;
    std::unique_ptr<neural::Predictor> net;

    bool configure(const void* const* args) {
        const auto width = *static_cast<const GDExtensionInt*>(args[0]);
        if (width <= 0 || length(args[6], float_size) != 1) return false;
        neural::Weights w;
        w.input_size = width;
        int i = 1;
        for (auto dest : {&w.w1, &w.b1, &w.w2, &w.b2, &w.w3}) {
            const auto n = length(args[i], float_size);
            if (!n) return false;
            const auto* values = float_data(args[i++], 0);
            for (std::size_t j = 0; j < n; ++j) {
                if (!std::isfinite(values[j])) return false;
            }
            dest->assign(values, values + n);
        }
        w.b3 = *float_data(args[6], 0);
        if (!std::isfinite(w.b3)) return false;
        net = std::make_unique<neural::Predictor>(std::move(w));
        return true;
    }
};

struct GridInstance {
    std::mutex lock;
    std::unique_ptr<neural::BattleGrid> grid;
};

template<class T>
GDExtensionObjectPtr create(void* class_name, GDExtensionBool notify) {
    auto* instance = new (std::nothrow) T;
    if (!instance) return nullptr;
    Name base("RefCounted"), name(static_cast<const char*>(class_name));
    auto object = API(ClassdbConstructObject3, "classdb_construct_object3")(&base.storage);
    API(ObjectSetInstance, "object_set_instance")(object, &name.storage, instance);
    if (notify) {
        GDExtensionInt post_initialize = 0;
        GDExtensionBool reversed = false;
        const void* args[] = {&post_initialize, &reversed};
        API(ObjectMethodBindPtrcall, "object_method_bind_ptrcall")(notification, object, args, nullptr);
    }
    return object;
}

struct Method {
    const char* name;
    GDExtensionVariantType result;
    int count;
    GDExtensionVariantType types[8];
    const char* names[8];
};
Method configure{"configure", BOOL, 7, {INT, FLOATS, FLOATS, FLOATS, FLOATS, FLOATS, FLOATS},
                 {"input_size", "w1", "b1", "w2", "b2", "w3", "b3"}};
Method predict{"predict", FLOAT, 1, {FLOATS}, {"input"}};
Method setup{"setup", BOOL, 3, {INT, INTS, INT}, {"width", "costs", "blocked"}};
Method advance{"advance", INTS, 2, {INTS, INTS}, {"cells", "previous"}};
Method encode{"encode", FLOATS, 2, {DOUBLES, INTS}, {"units", "paths"}};

int argument(const void* ptr) {
    const auto n = *static_cast<const GDExtensionInt*>(ptr);
    if (n < 0 || n > std::numeric_limits<int>::max()) return -1;
    return static_cast<int>(n);
}

neural::Snapshot snapshot(const void* packed) {
    const auto n = length(packed, int_size);
    return {n ? int_data(packed, 0) : nullptr, n};
}

template<class T, class Getter>
void write_array(void* out, const std::vector<T>& data, GDExtensionPtrBuiltInMethod resize, Getter get) {
    GDExtensionInt size = data.size(), error = 0;
    const void* values[] = {&size};
    resize(out, values, &error, 1);
    if (!error && size) std::copy(data.begin(), data.end(), get(out, 0));
}

void grid_call(void* method, GridInstance& self, const void* const* args, void* out) {
    std::lock_guard<std::mutex> guard(self.lock);
    if (method == &setup) {
        const auto terrain = snapshot(args[1]);
        if (!self.grid && terrain.size) {
            self.grid = std::make_unique<neural::BattleGrid>(
                    argument(args[0]), terrain.data, terrain.size, argument(args[2]));
            *static_cast<GDExtensionBool*>(out) = true;
        }
    } else if (self.grid && method == &advance) {
        const auto cells = snapshot(args[0]);
        const auto result = self.grid->advance(cells.data, cells.size, snapshot(args[1]));
        write_array(out, result, resize_int, write_int);
    } else if (self.grid && method == &encode) {
        const auto size = length(args[0], double_size);
        if (!size) return;
        const auto result = self.grid->encode(double_data(args[0], 0), size, snapshot(args[1]));
        write_array(out, result, resize_float, write_float);
    }
}

// Both Godot call paths share validation. Never unwind C++ exceptions into Godot.
void ptrcall(void* method, void* instance, const void* const* args, void* out) noexcept {
    const auto result = static_cast<Method*>(method)->result;
    if (result == BOOL) *static_cast<GDExtensionBool*>(out) = false;
    try {
        if (method == &setup || method == &advance || method == &encode) {
            grid_call(method, *static_cast<GridInstance*>(instance), args, out);
            return;
        }
        auto& self = *static_cast<Instance*>(instance);
        std::lock_guard<std::mutex> guard(self.lock);
        if (method == &configure) {
            *static_cast<GDExtensionBool*>(out) = self.configure(args);
        } else {
            const auto n = length(args[0], float_size);
            *static_cast<double*>(out) = self.net && n ? self.net->predict(float_data(args[0], 0), n) : NAN;
        }
    } catch (...) {
        // A failed setup returns false, a rejected array request returns empty.
        if (result == FLOAT) *static_cast<double*>(out) = NAN;
    }
}

void call(void* method, void* instance, const void* const* args, GDExtensionInt count,
          void* out, GDExtensionCallError* error) {
    const auto& spec = *static_cast<Method*>(method);
    if (count != spec.count) {
        *error = {count < spec.count ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS :
                                      GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS, 0, spec.count};
        return;
    }
    const void* raw[8];
    for (int i = 0; i < count; ++i) {
        if (variant_type(args[i]) != spec.types[i]) {
            *error = {GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT, i, spec.types[i]};
            return;
        }
        raw[i] = internal[spec.types[i]](const_cast<void*>(args[i]));
    }
    error->error = GDEXTENSION_CALL_OK;
    if (spec.result == FLOATS || spec.result == INTS) {
        destroy_variant(out);
        construct(spec.result, out, nullptr, 0, error);
        if (error->error == GDEXTENSION_CALL_OK) ptrcall(method, instance, raw, internal[spec.result](out));
        return;
    }
    GDExtensionBool ok;
    double score;
    void* result = spec.result == BOOL ? static_cast<void*>(&ok) : static_cast<void*>(&score);
    ptrcall(method, instance, raw, result);
    destroy_variant(out);
    (spec.result == BOOL ? wrap_bool : wrap_float)(out, result);
}

void bind(void* library, Name& cls, Method& method) {
    Name name(method.name), empty("");
    std::uintptr_t hint;
    API(StringNewWithLatin1Chars, "string_new_with_latin1_chars")(&hint, "");
    GDExtensionPropertyInfo result{method.result,
                                   &empty.storage, &empty.storage, 0, &hint, 6};
    GDExtensionPropertyInfo args[8]{};
    GDExtensionClassMethodArgumentMetadata metadata[8]{};
    std::uintptr_t names[8];
    for (int i = 0; i < method.count; ++i) {
        API(StringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars")(&names[i], method.names[i], false);
        args[i] = {method.types[i], &names[i], &empty.storage, 0, &hint, 6};
    }
    GDExtensionClassMethodInfo info{};
    info.name = &name.storage;
    info.method_userdata = &method;
    info.call_func = call;
    info.ptrcall_func = ptrcall;
    info.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL;
    info.has_return_value = true;
    info.return_value_info = &result;
    if (method.result == FLOAT) info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
    info.argument_count = method.count;
    info.arguments_info = args;
    info.arguments_metadata = metadata;
    API(ClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method")(library, &cls.storage, &info);
    auto destroy = API(VariantGetPtrDestructor, "variant_get_ptr_destructor");
    for (int i = 0; i < method.count; ++i) destroy(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&names[i]);
    destroy(GDEXTENSION_VARIANT_TYPE_STRING)(&hint);
}

char predictor_class[] = "NativeNeuralPredictor";
char grid_class[] = "NativeBattleGrid";
bool registered = false;

template<class T>
void register_class(void* library, char* class_name, std::initializer_list<Method*> methods) {
    Name cls(class_name), parent("RefCounted");
    GDExtensionClassCreationInfo6 info{};
    info.is_exposed = true;
    info.class_userdata = class_name;
    info.create_instance_func = create<T>;
    info.free_instance_func = [](void*, void* p) { delete static_cast<T*>(p); };
    info.get_virtual_func = [](void*, const void*, uint32_t) -> GDExtensionClassCallVirtual { return nullptr; };
    API(ClassdbRegisterExtensionClass6, "classdb_register_extension_class6")(library, &cls.storage, &parent.storage, &info);
    for (auto* method : methods) bind(library, cls, *method);
}

void initialize(void* library, GDExtensionInitializationLevel level) {
    if (level != SCENE) return;
    variant_type = API(VariantGetType, "variant_get_type");
    destroy_variant = API(VariantDestroy, "variant_destroy");
    float_data = API(PackedFloat32ArrayOperatorIndexConst, "packed_float32_array_operator_index_const");
    int_data = API(PackedInt32ArrayOperatorIndexConst, "packed_int32_array_operator_index_const");
    double_data = API(PackedFloat64ArrayOperatorIndexConst, "packed_float64_array_operator_index_const");
    write_float = API(PackedFloat32ArrayOperatorIndex, "packed_float32_array_operator_index");
    write_int = API(PackedInt32ArrayOperatorIndex, "packed_int32_array_operator_index");
    construct = API(VariantConstruct, "variant_construct");
    for (auto type : {INT, INTS, FLOATS, DOUBLES}) {
        internal[type] = API(GetVariantGetInternalPtrFunc, "variant_get_ptr_internal_getter")(type);
    }
    auto wrap = API(GetVariantFromTypeConstructor, "get_variant_from_type_constructor");
    wrap_bool = wrap(BOOL);
    wrap_float = wrap(FLOAT);
    // Method signature hashes from Godot 4.8's --dump-extension-api.
    Name size("size"), object("Object"), notify("notification");
    auto builtin = API(VariantGetPtrBuiltinMethod, "variant_get_ptr_builtin_method");
    float_size = builtin(FLOATS, &size.storage, 3173160232);
    int_size = builtin(INTS, &size.storage, 3173160232);
    double_size = builtin(DOUBLES, &size.storage, 3173160232);
    Name resize("resize");
    resize_int = builtin(INTS, &resize.storage, 848867239);
    resize_float = builtin(FLOATS, &resize.storage, 848867239);
    notification = API(ClassdbGetMethodBind, "classdb_get_method_bind")(&object.storage, &notify.storage, 4023243586);
    if (!float_size || !int_size || !double_size || !resize_int || !resize_float || !notification) return;

    register_class<Instance>(library, predictor_class, {&configure, &predict});
    register_class<GridInstance>(library, grid_class, {&setup, &advance, &encode});
    registered = true;
}

void terminate(void* library, GDExtensionInitializationLevel level) {
    if (level != SCENE || !registered) return;
    for (auto* type : {grid_class, predictor_class}) {
        Name cls(type);
        API(ClassdbUnregisterExtensionClass, "classdb_unregister_extension_class")(library, &cls.storage);
    }
    registered = false;
}
}  // namespace

#ifdef _WIN32
#define NEURAL_EXPORT __declspec(dllexport)
#else
#define NEURAL_EXPORT __attribute__((visibility("default")))
#endif

extern "C" NEURAL_EXPORT GDExtensionBool neural_init(
        GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library,
        GDExtensionInitialization* init) {
    lookup = get_proc;
    init->minimum_initialization_level = SCENE;
    init->userdata = library;
    init->initialize = initialize;
    init->deinitialize = terminate;
    return true;
}
