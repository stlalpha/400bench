/* Test-only MATRMD boundary; native QSYSINC headers define the real ABI. */
typedef struct {
    int Template_Size, Bytes_Used;
    struct { struct { int Info_Offset; } Aux_Storage; } _MATRMD_Data;
} _MATRMD_Template_T;
typedef struct {
    short Unit_Num;
    char Disk_Type[4];
    unsigned char Bus_Num2, Bus_Unit2, Controller2, Actuator2;
    char identity[4];
    unsigned Blocks_To_Req, Blocks_From_Req, Blocks_To, Blocks_From;
} _MATRMD12_Unit_T;
