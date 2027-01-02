/* The C shim between C Lua 5.5 and a .NET host, from B2's probe/lua/cshim/shim.c, reduced to what the combined
   probe's lua mode calls, and portable: it uses only the C library, so one source builds on Windows, Linux and macOS.
   Every lua_error and longjmp stays in C: each host call that can raise runs inside lua_pcall, and returns a status. */
#include <stdlib.h>
#include <string.h>

#include "lauxlib.h"
#include "lua.h"
#include "lualib.h"

#if defined(_WIN32)
#define SHIM_API __declspec(dllexport)
#else
#define SHIM_API __attribute__((visibility("default")))
#endif

typedef struct shim_state {
  lua_State *L;
  size_t used, limit;
} shim_state;

/* B2's counting allocator: it refuses an allocation past the limit before it's made, so Lua raises a memory error. */
static void *counting_alloc(void *ud, void *ptr, size_t osize, size_t nsize) {
  shim_state *S = ud;
  size_t old = ptr ? osize : 0;
  if (nsize == 0) {
    S->used -= old;
    free(ptr);
    return NULL;
  }
  if (S->limit && nsize > old && S->used - old + nsize > S->limit) return NULL;
  void *block = realloc(ptr, nsize);
  if (block) S->used = S->used - old + nsize;
  return block;
}

/* A state with B2's restricted libraries, without dofile and loadfile. A memory limit of 0 sets none. */
SHIM_API shim_state *shim_new(size_t memory_limit) {
  shim_state *S = calloc(1, sizeof *S);
  if (!S) return NULL;
  S->L = lua_newstate(counting_alloc, S, 0x5eed);
  if (!S->L) {
    free(S);
    return NULL;
  }
  luaL_openselectedlibs(S->L, LUA_GLIBK | LUA_STRLIBK | LUA_TABLIBK | LUA_MATHLIBK | LUA_UTF8LIBK, 0);
  lua_pushnil(S->L);
  lua_setglobal(S->L, "dofile");
  lua_pushnil(S->L);
  lua_setglobal(S->L, "loadfile");
  S->limit = memory_limit;
  return S;
}

SHIM_API void shim_close(shim_state *S) {
  lua_close(S->L);
  free(S);
}

static int traceback(lua_State *L) {
  const char *message = lua_tostring(L, 1);
  luaL_traceback(L, L, message ? message : "(error object is not a string)", 1);
  return 1;
}

static void copy_out(lua_State *L, char *out, int out_size) {
  size_t length;
  const char *text = luaL_tolstring(L, -1, &length);
  if (out_size > 0) {
    size_t n = length < (size_t)out_size - 1 ? length : (size_t)out_size - 1;
    memcpy(out, text, n);
    out[n] = 0;
  }
  lua_pop(L, 1);
}

/* Loads source in text mode as "@name", calls it with a traceback handler, and writes its first result or the
   error message to out. Returns the Lua status. */
SHIM_API int shim_run(shim_state *S, const char *name, const char *source, size_t length, char *out, int out_size) {
  lua_State *L = S->L;
  int top = lua_gettop(L);
  lua_pushcfunction(L, traceback);
  char chunk_name[256] = "@";
  strncat(chunk_name, name, sizeof chunk_name - 2);
  int status = luaL_loadbufferx(L, source, length, chunk_name, "t");
  if (status == LUA_OK) status = lua_pcall(L, 0, 1, top + 1);
  copy_out(L, out, out_size);
  lua_settop(L, top);
  return status;
}

/* One call of a global function with a record { name = ..., values = { ... } } the host gives as flat values, whose
   result record's integer total and string label come back. The table building, the call and the reading run inside
   one protected call, so no error can reach the host's frames. */
typedef struct record_call {
  const char *function;
  const char *name;
  const long long *values;
  int value_count;
  long long total;   /* out */
  char *label;       /* out, with its size */
  int label_size;
} record_call;

static int call_record(lua_State *L) {
  record_call *call = lua_touserdata(L, 1);
  if (lua_getglobal(L, call->function) != LUA_TFUNCTION) return luaL_error(L, "no global function %s", call->function);
  lua_createtable(L, 0, 2);
  lua_pushstring(L, call->name);
  lua_setfield(L, -2, "name");
  lua_createtable(L, call->value_count, 0);
  for (int i = 0; i < call->value_count; i++) {
    lua_pushinteger(L, call->values[i]);
    lua_rawseti(L, -2, i + 1);
  }
  lua_setfield(L, -2, "values");
  lua_call(L, 1, 1);
  if (!lua_istable(L, -1)) return luaL_error(L, "%s returned a %s, not a table", call->function, luaL_typename(L, -1));
  int is_integer;
  lua_getfield(L, -1, "total");
  call->total = lua_tointegerx(L, -1, &is_integer);
  if (!is_integer) return luaL_error(L, "the result's total is a %s, not an integer", luaL_typename(L, -1));
  lua_pop(L, 1);
  if (lua_getfield(L, -1, "label") != LUA_TSTRING) return luaL_error(L, "the result's label is a %s, not a string", luaL_typename(L, -1));
  copy_out(L, call->label, call->label_size);
  return 0;
}

/* Returns the Lua status; on an error, label holds its message. */
SHIM_API int shim_call_record(shim_state *S, record_call *call) {
  lua_State *L = S->L;
  int top = lua_gettop(L);
  lua_pushcfunction(L, traceback);
  lua_pushcfunction(L, call_record);
  lua_pushlightuserdata(L, call);
  int status = lua_pcall(L, 1, 0, top + 1);
  if (status != LUA_OK) copy_out(L, call->label, call->label_size);
  lua_settop(L, top);
  return status;
}
