/*
 * Ultrareal native bridge: a minimal pure-C GDExtension (no godot-cpp).
 *
 * Registers one RefCounted class, UltrarealNative:
 *   init() -> int                         ur_init()
 *   send(frame: PackedByteArray) -> void  ur_send() on one whole frame
 *   poll(max_bytes: int) -> PackedByteArray
 *       whole pending frames, concatenated; at least one frame is returned
 *       even when it is larger than max_bytes; empty when nothing is pending.
 *       Small frames are batched up to min(max_bytes, 256 KiB) per call; a
 *       frame of 256 KiB or more is returned alone. Call until empty to drain.
 *   pending() -> int                      ur_pending()
 *   shutdown() -> void                    ur_shutdown()
 *
 * The bridge contains no simulation logic. It only moves bytes between
 * Godot's PackedByteArray and the core's C ABI (bridge/include/ultrareal_core.h),
 * copying in both directions. Built against gdextension_interface.h dumped
 * from Godot 4.5.2; uses only interface functions available since 4.4.
 */
#if !defined(_WIN32) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE /* dladdr / Dl_info on glibc */
#endif
#include <stdlib.h>
#include <string.h>

#include "gdextension_interface.h"
#include "ultrareal_core.h"

#if defined(_WIN32)
#include <windows.h>
#define UR_EXPORT __declspec(dllexport)
#else
#include <dlfcn.h>
#define UR_EXPORT __attribute__((visibility("default")))
#endif

/* Opaque storage sizes for 64-bit, single-precision builds (extension_api.json, float_64). */
#define SIZE_STRING_NAME 8
#define SIZE_STRING 8
#define SIZE_PACKED_ARRAY 16

/* Method hashes from extension_api.json (stable across 4.x for these signatures). */
#define HASH_PBA_SIZE 3173160232u
#define HASH_PBA_RESIZE 848867239u
#define HASH_OBJECT_NOTIFICATION 4023243586u

typedef struct { uint8_t opaque[SIZE_STRING_NAME]; } StringName;
typedef struct { uint8_t opaque[SIZE_STRING]; } GString;
typedef struct { uint8_t opaque[SIZE_PACKED_ARRAY]; } PackedByteArray;

static struct {
	GDExtensionClassLibraryPtr library;
	GDExtensionInterfacePrintError print_error;
	GDExtensionInterfaceStringNameNewWithLatin1Chars string_name_new;
	GDExtensionInterfaceStringNewWithUtf8Chars string_new;
	GDExtensionInterfaceClassdbConstructObject2 construct_object;
	GDExtensionInterfaceClassdbGetMethodBind get_method_bind;
	GDExtensionInterfaceObjectMethodBindPtrcall method_bind_ptrcall;
	GDExtensionInterfaceObjectSetInstance object_set_instance;
	GDExtensionInterfaceClassdbRegisterExtensionClass4 register_class; /* ...5 has the same signature */
	GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
	GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
	GDExtensionInterfaceVariantGetType variant_get_type;
	GDExtensionInterfacePackedByteArrayOperatorIndex pba_index;
	GDExtensionInterfacePackedByteArrayOperatorIndexConst pba_index_const;

	GDExtensionPtrDestructor string_name_destroy;
	GDExtensionPtrDestructor string_destroy;
	GDExtensionPtrConstructor pba_construct; /* default */
	GDExtensionPtrDestructor pba_destroy;
	GDExtensionInterfaceVariantGetPtrBuiltinMethod get_builtin;
	GDExtensionPtrBuiltInMethod pba_size;
	GDExtensionPtrBuiltInMethod pba_resize;
	GDExtensionMethodBindPtr object_notification;

	GDExtensionVariantFromTypeConstructorFunc variant_from_int;
	GDExtensionVariantFromTypeConstructorFunc variant_from_pba;
	GDExtensionTypeFromVariantConstructorFunc int_from_variant;
	GDExtensionTypeFromVariantConstructorFunc pba_from_variant;

	StringName class_name;
	StringName parent_name;
} g;

typedef struct {
	GDExtensionObjectPtr owner;
} UltrarealNative;

#define ERR(msg) g.print_error(msg, __func__, __FILE__, __LINE__, 0)

/* ---------- PackedByteArray helpers ---------- */

static int64_t pba_size(const PackedByteArray *a) {
	int64_t n = 0;
	g.pba_size((GDExtensionTypePtr)a, NULL, &n, 0);
	return n;
}

static void pba_resize(PackedByteArray *a, int64_t n) {
	int64_t err = 0;
	const GDExtensionConstTypePtr args[1] = { &n };
	g.pba_resize(a, args, &err, 1);
}

/* ---------- methods (shared by ptrcall and Variant call paths) ---------- */

static int64_t do_init(void) { return ur_init(); }

static void do_send(const PackedByteArray *frame) {
	int64_t n = pba_size(frame);
	if (n <= 0 || n > UINT32_MAX) {
		return;
	}
	ur_send(g.pba_index_const(frame, 0), (uint32_t)n);
}

/* Frames at least this big are polled one at a time straight into an
 * exactly sized PackedByteArray (no extra copy). Smaller frames are batched
 * through a per-thread scratch buffer of this size and copied once, which
 * avoids sizing the result for max_bytes on every call (measured: resizing a
 * PackedByteArray to 4 MiB per poll cost ~40 us; see docs/reports/native-bridge.md). */
#define BATCH_BYTES (256u * 1024u)

/* Fills out (a constructed PackedByteArray) with whole pending frames:
 * at least one frame if any is pending (even if larger than max_bytes),
 * otherwise as many as fit in min(max_bytes, BATCH_BYTES). */
static void do_poll(int64_t max_bytes, PackedByteArray *out) {
	static _Thread_local uint8_t *scratch; /* one per calling thread, never freed */
	uint32_t next = ur_pending();
	if (next == 0) {
		pba_resize(out, 0);
		return;
	}
	if (next >= BATCH_BYTES || max_bytes <= (int64_t)next) {
		pba_resize(out, next);
		uint32_t n = ur_poll(g.pba_index(out, 0), next);
		pba_resize(out, n);
		return;
	}
	if (!scratch && !(scratch = malloc(BATCH_BYTES))) {
		pba_resize(out, 0);
		return;
	}
	uint32_t cap = max_bytes < (int64_t)BATCH_BYTES ? (uint32_t)max_bytes : BATCH_BYTES;
	uint32_t n = ur_poll(scratch, cap);
	pba_resize(out, n);
	if (n > 0) {
		memcpy(g.pba_index(out, 0), scratch, n);
	}
}

static int64_t do_pending(void) { return ur_pending(); }

static void do_shutdown(void) { ur_shutdown(); }

/* ---------- ptrcall wrappers ---------- */

static void ptr_init(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	*(int64_t *)ret = do_init();
}
static void ptr_send(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	do_send((const PackedByteArray *)args[0]);
}
static void ptr_poll(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	/* ret points to an initialized PackedByteArray. */
	do_poll(*(const int64_t *)args[0], (PackedByteArray *)ret);
}
static void ptr_pending(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	*(int64_t *)ret = do_pending();
}
static void ptr_shutdown(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	do_shutdown();
}

/* ---------- Variant call wrappers ---------- */

static int check_args(const GDExtensionConstVariantPtr *args, GDExtensionInt argc, GDExtensionInt want,
		GDExtensionVariantType type, GDExtensionCallError *err) {
	if (argc < want) {
		err->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		err->expected = (int32_t)want;
		return 0;
	}
	if (argc > want) {
		err->error = GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		err->expected = (int32_t)want;
		return 0;
	}
	if (want == 1 && g.variant_get_type(args[0]) != type) {
		err->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
		err->argument = 0;
		err->expected = type;
		return 0;
	}
	err->error = GDEXTENSION_CALL_OK;
	return 1;
}

static void var_init(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *err) {
	if (!check_args(args, argc, 0, 0, err)) return;
	int64_t r = do_init();
	g.variant_from_int(ret, &r);
}
static void var_send(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *err) {
	if (!check_args(args, argc, 1, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, err)) return;
	PackedByteArray frame;
	g.pba_from_variant(&frame, (GDExtensionVariantPtr)args[0]); /* shares the COW buffer, no byte copy */
	do_send(&frame);
	g.pba_destroy(&frame);
}
static void var_poll(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *err) {
	if (!check_args(args, argc, 1, GDEXTENSION_VARIANT_TYPE_INT, err)) return;
	int64_t max_bytes = 0;
	g.int_from_variant(&max_bytes, (GDExtensionVariantPtr)args[0]);
	PackedByteArray out;
	g.pba_construct(&out, NULL);
	do_poll(max_bytes, &out);
	g.variant_from_pba(ret, &out);
	g.pba_destroy(&out);
}
static void var_pending(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *err) {
	if (!check_args(args, argc, 0, 0, err)) return;
	int64_t r = do_pending();
	g.variant_from_int(ret, &r);
}
static void var_shutdown(void *ud, GDExtensionClassInstancePtr inst, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *err) {
	if (!check_args(args, argc, 0, 0, err)) return;
	do_shutdown();
}

/* ---------- class lifecycle ---------- */

static GDExtensionObjectPtr create_instance(void *class_userdata, GDExtensionBool notify_postinitialize) {
	GDExtensionObjectPtr obj = g.construct_object(&g.parent_name);
	UltrarealNative *self = calloc(1, sizeof *self);
	self->owner = obj;
	g.object_set_instance(obj, &g.class_name, self);
	if (notify_postinitialize && g.object_notification) {
		int64_t what = 0; /* Object::NOTIFICATION_POSTINITIALIZE */
		GDExtensionBool reversed = 0;
		const GDExtensionConstTypePtr args[2] = { &what, &reversed };
		g.method_bind_ptrcall(g.object_notification, obj, args, NULL);
	}
	return obj;
}

static void free_instance(void *class_userdata, GDExtensionClassInstancePtr instance) {
	/* The core is process-global and is stopped by shutdown() or at extension
	 * deinitialization, not per instance (several instances share it). */
	free(instance);
}

static GDExtensionClassCallVirtual get_virtual(void *class_userdata, GDExtensionConstStringNamePtr name, uint32_t hash) {
	return NULL;
}

/* ---------- registration ---------- */

typedef struct {
	const char *name;
	GDExtensionClassMethodCall call;
	GDExtensionClassMethodPtrCall ptrcall;
	GDExtensionVariantType ret_type; /* NIL = no return value */
	GDExtensionVariantType arg_type; /* NIL = no argument */
	const char *arg_name;
} MethodDef;

static void register_method(const MethodDef *m) {
	StringName method_name, empty_sn, arg_name;
	GString empty_str;
	g.string_name_new(&method_name, m->name, 0);
	g.string_name_new(&empty_sn, "", 0);
	g.string_name_new(&arg_name, m->arg_name ? m->arg_name : "", 0);
	g.string_new(&empty_str, "");

	GDExtensionPropertyInfo ret_info = { m->ret_type, &empty_sn, &empty_sn, 0, &empty_str, 6 /* PROPERTY_USAGE_DEFAULT */ };
	GDExtensionPropertyInfo arg_info = { m->arg_type, &arg_name, &empty_sn, 0, &empty_str, 6 };
	GDExtensionClassMethodArgumentMetadata ret_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	GDExtensionClassMethodArgumentMetadata arg_meta = m->arg_type == GDEXTENSION_VARIANT_TYPE_INT
			? GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64
			: GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	if (m->ret_type == GDEXTENSION_VARIANT_TYPE_INT) {
		ret_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
	}
	int has_arg = m->arg_type != GDEXTENSION_VARIANT_TYPE_NIL;

	GDExtensionClassMethodInfo info = {
		.name = &method_name,
		.method_userdata = NULL,
		.call_func = m->call,
		.ptrcall_func = m->ptrcall,
		.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT,
		.has_return_value = m->ret_type != GDEXTENSION_VARIANT_TYPE_NIL,
		.return_value_info = &ret_info,
		.return_value_metadata = ret_meta,
		.argument_count = has_arg ? 1 : 0,
		.arguments_info = has_arg ? &arg_info : NULL,
		.arguments_metadata = has_arg ? &arg_meta : NULL,
		.default_argument_count = 0,
		.default_arguments = NULL,
	};
	g.register_method(g.library, &g.class_name, &info);

	g.string_name_destroy(&method_name);
	g.string_name_destroy(&empty_sn);
	g.string_name_destroy(&arg_name);
	g.string_destroy(&empty_str);
}

static void initialize(void *userdata, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	StringName sn;
	g.string_name_new(&sn, "size", 0);
	g.pba_size = g.get_builtin(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &sn, HASH_PBA_SIZE);
	g.string_name_destroy(&sn);
	g.string_name_new(&sn, "resize", 0);
	g.pba_resize = g.get_builtin(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &sn, HASH_PBA_RESIZE);
	g.string_name_destroy(&sn);
	if (!g.pba_size || !g.pba_resize) {
		ERR("UltrarealNative: PackedByteArray size/resize not found (API hash changed?); class not registered");
		return;
	}

	g.string_name_new(&g.class_name, "UltrarealNative", 0);
	g.string_name_new(&g.parent_name, "RefCounted", 0);

	StringName obj_sn, notif_sn;
	g.string_name_new(&obj_sn, "Object", 0);
	g.string_name_new(&notif_sn, "notification", 0);
	g.object_notification = g.get_method_bind(&obj_sn, &notif_sn, HASH_OBJECT_NOTIFICATION);
	g.string_name_destroy(&obj_sn);
	g.string_name_destroy(&notif_sn);

	GDExtensionClassCreationInfo4 info = {
		.is_virtual = 0,
		.is_abstract = 0,
		.is_exposed = 1,
		.is_runtime = 0,
		.create_instance_func = create_instance,
		.free_instance_func = free_instance,
		.get_virtual_func = get_virtual,
	};
	g.register_class(g.library, &g.class_name, &g.parent_name, &info);

	static const MethodDef methods[] = {
		{ "init", var_init, ptr_init, GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_NIL, NULL },
		{ "send", var_send, ptr_send, GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, "frame" },
		{ "poll", var_poll, ptr_poll, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, GDEXTENSION_VARIANT_TYPE_INT, "max_bytes" },
		{ "pending", var_pending, ptr_pending, GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_NIL, NULL },
		{ "shutdown", var_shutdown, ptr_shutdown, GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_NIL, NULL },
	};
	for (size_t i = 0; i < sizeof methods / sizeof methods[0]; i++) {
		register_method(&methods[i]);
	}
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	/* Stop engine goroutines before Godot tears down. The Go runtime itself
	 * cannot be unloaded; see "reloadable = false" in the .gdextension. */
	ur_shutdown();
	g.unregister_class(g.library, &g.class_name);
	g.string_name_destroy(&g.class_name);
	g.string_name_destroy(&g.parent_name);
}

/* pin_library keeps this library mapped until the process exits. The Go
 * runtime linked into it cannot be unloaded: its background threads (sysmon,
 * GC workers, idle Ms) keep running after ur_shutdown, and Godot closes
 * extension libraries during its own shutdown. If the code is unmapped while
 * such a thread runs, the process dies with SIGSEGV after everything else
 * finished (the intermittent rc=139 at exit seen in CI on Linux; macOS
 * refuses to unload images with thread-local storage, so it never showed
 * there). RTLD_NODELETE / GET_MODULE_HANDLE_EX_FLAG_PIN make the loader's
 * close a no-op for this image. */
static void pin_library(void) {
#if defined(_WIN32)
	HMODULE h = NULL;
	GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
			(LPCWSTR)(void *)&pin_library, &h);
#else
	Dl_info info;
	if (dladdr((void *)&pin_library, &info) && info.dli_fname) {
		/* Already loaded: RTLD_NOLOAD only adds the NODELETE flag (and a
		 * reference that is never released). */
		void *h = dlopen(info.dli_fname, RTLD_NOW | RTLD_NOLOAD | RTLD_NODELETE);
		(void)h;
	}
#endif
}

#define LOAD(field, name) \
	do { \
		g.field = (__typeof__(g.field))get_proc(name); \
		if (!g.field) return 0; \
	} while (0)

UR_EXPORT GDExtensionBool ultrareal_native_init(GDExtensionInterfaceGetProcAddress get_proc,
		GDExtensionClassLibraryPtr library, GDExtensionInitialization *r_init) {
	pin_library();
	g.library = library;
	LOAD(print_error, "print_error");
	LOAD(string_name_new, "string_name_new_with_latin1_chars");
	LOAD(string_new, "string_new_with_utf8_chars");
	LOAD(construct_object, "classdb_construct_object2");
	LOAD(get_method_bind, "classdb_get_method_bind");
	LOAD(method_bind_ptrcall, "object_method_bind_ptrcall");
	LOAD(object_set_instance, "object_set_instance");
	LOAD(register_method, "classdb_register_extension_class_method");
	LOAD(unregister_class, "classdb_unregister_extension_class");
	LOAD(variant_get_type, "variant_get_type");
	LOAD(pba_index, "packed_byte_array_operator_index");
	LOAD(pba_index_const, "packed_byte_array_operator_index_const");
	/* Prefer the 4.5 entry point; fall back to the identical 4.4 one. */
	g.register_class = (__typeof__(g.register_class))get_proc("classdb_register_extension_class5");
	if (!g.register_class) {
		LOAD(register_class, "classdb_register_extension_class4");
	}

	GDExtensionInterfaceVariantGetPtrDestructor get_dtor;
	GDExtensionInterfaceVariantGetPtrConstructor get_ctor;
	GDExtensionInterfaceVariantGetPtrBuiltinMethod get_builtin;
	GDExtensionInterfaceGetVariantFromTypeConstructor from_type;
	GDExtensionInterfaceGetVariantToTypeConstructor to_type;
	get_dtor = (__typeof__(get_dtor))get_proc("variant_get_ptr_destructor");
	get_ctor = (__typeof__(get_ctor))get_proc("variant_get_ptr_constructor");
	get_builtin = (__typeof__(get_builtin))get_proc("variant_get_ptr_builtin_method");
	from_type = (__typeof__(from_type))get_proc("get_variant_from_type_constructor");
	to_type = (__typeof__(to_type))get_proc("get_variant_to_type_constructor");
	if (!get_dtor || !get_ctor || !get_builtin || !from_type || !to_type) {
		return 0;
	}
	g.string_name_destroy = get_dtor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
	g.string_destroy = get_dtor(GDEXTENSION_VARIANT_TYPE_STRING);
	g.pba_construct = get_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
	g.pba_destroy = get_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);

	g.get_builtin = get_builtin;
	g.variant_from_int = from_type(GDEXTENSION_VARIANT_TYPE_INT);
	g.variant_from_pba = from_type(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	g.int_from_variant = to_type(GDEXTENSION_VARIANT_TYPE_INT);
	g.pba_from_variant = to_type(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	if (!g.pba_construct || !g.pba_destroy) {
		return 0;
	}

	r_init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_init->userdata = NULL;
	r_init->initialize = initialize;
	r_init->deinitialize = deinitialize;
	return 1;
}
