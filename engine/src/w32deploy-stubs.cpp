/* Windows stubs for Mac deploy functions.
   deploy_macosx.cpp is guarded by _MACOSX/_LINUX so these symbols
   are missing on Windows. */

#include "prefix.h"
#include "globdefs.h"
#include "parsedef.h"
#include "deploy.h"

Exec_stat MCDeployToMacOSX(const MCDeployParameters& p_params) { return ES_ERROR; }
Exec_stat MCDeployToIOS(const MCDeployParameters& p_params, bool embedded) { return ES_ERROR; }
Exec_stat MCDeployDietMacOSX(const MCDeployDietParameters& p_params) { return ES_ERROR; }
Exec_stat MCDeployExtractMacOSX(MCStringRef p_filename, MCStringRef p_segment, MCStringRef p_section, void*& r_data, uint32_t& r_data_size) { return ES_ERROR; }
