/*
 ****************************************************************************
 *
 *                   "DHRYSTONE" Benchmark Program
 *                   -----------------------------
 *                                                                            
 *  Version:    C, Version 2.1
 *                                                                            
 *  File:       dhry_1.c (part 2 of 3)
 *
 *  Date:       May 25, 1988
 *
 *  Author:     Reinhold P. Weicker
 *
 ****************************************************************************
 */

#include "dhry.h"

/* Global Variables: */

Rec_Pointer     Ptr_Glob,
                Next_Ptr_Glob;
int             Int_Glob;
Boolean         Bool_Glob;
char            Ch_1_Glob,
                Ch_2_Glob;
int             Arr_1_Glob [50];
int             Arr_2_Glob [50] [50];

Enumeration     Func_1 ();
  /* forward declaration necessary since Enumeration may not simply be int */

#ifndef REG
        Boolean Reg = false;
#define REG
        /* REG becomes defined as empty */
        /* i.e. no register variables   */
#else
        Boolean Reg = true;
#endif

/* variables for time measurement: */

/* Platform timing, outside the unchanged Dhrystone workload. */
clock_t         Begin_Time, End_Time;
double          User_Time;
double          Microseconds, Dhrystones_Per_Second;
#define Too_Small_Time 10.0

/* end of variables for time measurement */


static int run_count (const char *text)
{
  long count = 0;
  while (*text >= '0' && *text <= '9')
  {
    if (count > 100000000L)
      return 0;
    count = count * 10 + (*text++ - '0');
  }
  if (*text != '\0' || count < 1 || count > 1000000000L)
    return 0;
  return (int)count;
}

/* Optional CL integration: count, 800-byte report, one-byte status.
 * S=scored, T=validated but too short, F=failed. No terminal I/O in this mode.
 * The timed loop and benchmark procedures remain unchanged.
 */
static int Integrated;
static char *Run_Report, *Run_Status;

static void report_line (int row, const char *text)
{
  size_t length = strlen(text);
  if (length > 80) length = 80;
  memcpy(Run_Report + row * 80, text, length);
}

int main (int argc, char *argv[])
/*****/

  /* main program, corresponds to procedures        */
  /* Main and Proc_0 in the Ada version             */
{
        One_Fifty       Int_1_Loc;
  REG   One_Fifty       Int_2_Loc;
        One_Fifty       Int_3_Loc;
  REG   char            Ch_Index;
        Enumeration     Enum_Loc;
        Str_30          Str_1_Loc;
        Str_30          Str_2_Loc;
  REG   int             Run_Index;
  REG   int             Number_Of_Runs;

  Integrated = argc == 4;
  if (Integrated)
  {
    Run_Report = argv[2];
    Run_Status = argv[3];
    memset(Run_Report, ' ', 800);
    *Run_Status = 'F';
    report_line(0, "Dhrystone 2.1: FAILED; no CPU score.");
  }
  if (argc == 2 || Integrated)
    Number_Of_Runs = run_count (argv[1]);
  else
    Number_Of_Runs = 0;
#if !defined(__ILEC400__) && !defined(__OS400__)
  if (argc == 1)
  {
    char line[64];
    char *newline;
    if (!Integrated) printf ("Please give the number of runs through the benchmark: ");
    fflush (stdout);
    if (fgets (line, sizeof line, stdin) != NULL)
    {
      newline = strchr (line, '\n');
      if (newline != NULL)
        *newline = '\0';
      if (newline != NULL || feof (stdin))
        Number_Of_Runs = run_count (line);
    }
  }
#endif
  if (Number_Of_Runs == 0)
  {
    if (Integrated) report_line(1, "Invalid iteration count.");
    if (!Integrated) fprintf (stderr, "Run count must be 1 through 1000000000.\n");
#if defined(__ILEC400__) || defined(__OS400__)
    if (!Integrated) fprintf (stderr, "Use CALL PGM(DSKBENCH/DHRYSTONE) PARM('1000').\n");
#endif
    return 1;
  }

  /* Initializations */

  Next_Ptr_Glob = (Rec_Pointer) malloc (sizeof (Rec_Type));
  Ptr_Glob = (Rec_Pointer) malloc (sizeof (Rec_Type));
  if (Ptr_Glob == NULL || Next_Ptr_Glob == NULL)
  {
    if (Integrated) report_line(1, "Allocation failed.");
    if (!Integrated) fprintf(stderr, "Allocation failed. No score.\n");
    return 1;
  }

  Ptr_Glob->Ptr_Comp                    = Next_Ptr_Glob;
  Ptr_Glob->Discr                       = Ident_1;
  Ptr_Glob->variant.var_1.Enum_Comp     = Ident_3;
  Ptr_Glob->variant.var_1.Int_Comp      = 40;
  strcpy (Ptr_Glob->variant.var_1.Str_Comp, 
          "DHRYSTONE PROGRAM, SOME STRING");
  strcpy (Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING");

  Arr_2_Glob [8][7] = 10;
        /* Was missing in published program. Without this statement,    */
        /* Arr_2_Glob [8][7] would have an undefined value.             */
        /* Warning: With 16-Bit processors and Number_Of_Runs > 32000,  */
        /* overflow may occur for this array element.                   */

  if (!Integrated) printf ("\n");
  if (!Integrated) printf ("Dhrystone Benchmark, Version 2.1 (Language: C)\n");
  if (!Integrated) printf ("\n");
  if (Reg)
  {
    if (!Integrated) printf ("Program compiled with 'register' attribute\n");
    if (!Integrated) printf ("\n");
  }
  else
  {
    if (!Integrated) printf ("Program compiled without 'register' attribute\n");
    if (!Integrated) printf ("\n");
  }
  if (!Integrated) printf ("Execution starts, %d runs through Dhrystone\n", Number_Of_Runs);

  /***************/
  /* Start timer */
  /***************/
 
  Begin_Time = clock();
  if (Begin_Time == (clock_t)-1)
  {
    if (Integrated) report_line(1, "CPU timer unavailable.");
    if (!Integrated) fprintf(stderr, "CPU timer unavailable. No score.\n");
    return 1;
  }

  for (Run_Index = 1; Run_Index <= Number_Of_Runs; ++Run_Index)
  {

    Proc_5();
    Proc_4();
      /* Ch_1_Glob == 'A', Ch_2_Glob == 'B', Bool_Glob == true */
    Int_1_Loc = 2;
    Int_2_Loc = 3;
    strcpy (Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING");
    Enum_Loc = Ident_2;
    Bool_Glob = ! Func_2 (Str_1_Loc, Str_2_Loc);
      /* Bool_Glob == 1 */
    while (Int_1_Loc < Int_2_Loc)  /* loop body executed once */
    {
      Int_3_Loc = 5 * Int_1_Loc - Int_2_Loc;
        /* Int_3_Loc == 7 */
      Proc_7 (Int_1_Loc, Int_2_Loc, &Int_3_Loc);
        /* Int_3_Loc == 7 */
      Int_1_Loc += 1;
    } /* while */
      /* Int_1_Loc == 3, Int_2_Loc == 3, Int_3_Loc == 7 */
    Proc_8 (Arr_1_Glob, Arr_2_Glob, Int_1_Loc, Int_3_Loc);
      /* Int_Glob == 5 */
    Proc_1 (Ptr_Glob);
    for (Ch_Index = 'A'; Ch_Index <= Ch_2_Glob; ++Ch_Index)
                             /* loop body executed twice */
    {
      if (Enum_Loc == Func_1 (Ch_Index, 'C'))
          /* then, not executed */
        {
        Proc_6 (Ident_1, &Enum_Loc);
        strcpy (Str_2_Loc, "DHRYSTONE PROGRAM, 3'RD STRING");
        Int_2_Loc = Run_Index;
        Int_Glob = Run_Index;
        }
    }
      /* Int_1_Loc == 3, Int_2_Loc == 3, Int_3_Loc == 7 */
    Int_2_Loc = Int_2_Loc * Int_1_Loc;
    Int_1_Loc = Int_2_Loc / Int_3_Loc;
    Int_2_Loc = 7 * (Int_2_Loc - Int_3_Loc) - Int_1_Loc;
      /* Int_1_Loc == 1, Int_2_Loc == 13, Int_3_Loc == 7 */
    Proc_2 (&Int_1_Loc);
      /* Int_1_Loc == 5 */

  } /* loop "for Run_Index" */

  /**************/
  /* Stop timer */
  /**************/
  
  End_Time = clock();
  if (End_Time == (clock_t)-1 || End_Time <= Begin_Time)
  {
    if (Integrated) report_line(1, "CPU timer unavailable or no positive interval.");
    if (!Integrated) fprintf(stderr, "CPU timer unavailable or interval too short. No score.\n");
    return 2;
  }

  if (!Integrated) printf ("Execution ends\n");
  if (!Integrated) printf ("\n");
  if (!Integrated) printf ("Final values of the variables used in the benchmark:\n");
  if (!Integrated) printf ("\n");
  if (!Integrated) printf ("Int_Glob:            %d\n", Int_Glob);
  if (!Integrated) printf ("        should be:   %d\n", 5);
  if (!Integrated) printf ("Bool_Glob:           %d\n", Bool_Glob);
  if (!Integrated) printf ("        should be:   %d\n", 1);
  if (!Integrated) printf ("Ch_1_Glob:           %c\n", Ch_1_Glob);
  if (!Integrated) printf ("        should be:   %c\n", 'A');
  if (!Integrated) printf ("Ch_2_Glob:           %c\n", Ch_2_Glob);
  if (!Integrated) printf ("        should be:   %c\n", 'B');
  if (!Integrated) printf ("Arr_1_Glob[8]:       %d\n", Arr_1_Glob[8]);
  if (!Integrated) printf ("        should be:   %d\n", 7);
  if (!Integrated) printf ("Arr_2_Glob[8][7]:    %d\n", Arr_2_Glob[8][7]);
  if (!Integrated) printf ("        should be:   Number_Of_Runs + 10\n");
  if (!Integrated) printf ("Ptr_Glob->\n");
  if (!Integrated) printf ("  Ptr_Comp:          %p\n", (void *) Ptr_Glob->Ptr_Comp);
  if (!Integrated) printf ("        should be:   (implementation-dependent)\n");
  if (!Integrated) printf ("  Discr:             %d\n", Ptr_Glob->Discr);
  if (!Integrated) printf ("        should be:   %d\n", 0);
  if (!Integrated) printf ("  Enum_Comp:         %d\n", Ptr_Glob->variant.var_1.Enum_Comp);
  if (!Integrated) printf ("        should be:   %d\n", 2);
  if (!Integrated) printf ("  Int_Comp:          %d\n", Ptr_Glob->variant.var_1.Int_Comp);
  if (!Integrated) printf ("        should be:   %d\n", 17);
  if (!Integrated) printf ("  Str_Comp:          %s\n", Ptr_Glob->variant.var_1.Str_Comp);
  if (!Integrated) printf ("        should be:   DHRYSTONE PROGRAM, SOME STRING\n");
  if (!Integrated) printf ("Next_Ptr_Glob->\n");
  if (!Integrated) printf ("  Ptr_Comp:          %p\n", (void *) Next_Ptr_Glob->Ptr_Comp);
  if (!Integrated) printf ("        should be:   (implementation-dependent), same as above\n");
  if (!Integrated) printf ("  Discr:             %d\n", Next_Ptr_Glob->Discr);
  if (!Integrated) printf ("        should be:   %d\n", 0);
  if (!Integrated) printf ("  Enum_Comp:         %d\n", Next_Ptr_Glob->variant.var_1.Enum_Comp);
  if (!Integrated) printf ("        should be:   %d\n", 1);
  if (!Integrated) printf ("  Int_Comp:          %d\n", Next_Ptr_Glob->variant.var_1.Int_Comp);
  if (!Integrated) printf ("        should be:   %d\n", 18);
  if (!Integrated) printf ("  Str_Comp:          %s\n",
                                Next_Ptr_Glob->variant.var_1.Str_Comp);
  if (!Integrated) printf ("        should be:   DHRYSTONE PROGRAM, SOME STRING\n");
  if (!Integrated) printf ("Int_1_Loc:           %d\n", Int_1_Loc);
  if (!Integrated) printf ("        should be:   %d\n", 5);
  if (!Integrated) printf ("Int_2_Loc:           %d\n", Int_2_Loc);
  if (!Integrated) printf ("        should be:   %d\n", 13);
  if (!Integrated) printf ("Int_3_Loc:           %d\n", Int_3_Loc);
  if (!Integrated) printf ("        should be:   %d\n", 7);
  if (!Integrated) printf ("Enum_Loc:            %d\n", Enum_Loc);
  if (!Integrated) printf ("        should be:   %d\n", 1);
  if (!Integrated) printf ("Str_1_Loc:           %s\n", Str_1_Loc);
  if (!Integrated) printf ("        should be:   DHRYSTONE PROGRAM, 1'ST STRING\n");
  if (!Integrated) printf ("Str_2_Loc:           %s\n", Str_2_Loc);
  if (!Integrated) printf ("        should be:   DHRYSTONE PROGRAM, 2'ND STRING\n");
  if (!Integrated) printf ("\n");

  if (Int_Glob != 5 || Bool_Glob != 1 ||
      Ch_1_Glob != 'A' || Ch_2_Glob != 'B' ||
      Arr_1_Glob[8] != 7 || Arr_2_Glob[8][7] != Number_Of_Runs + 10 ||
      Ptr_Glob->Ptr_Comp != Next_Ptr_Glob ||
      Next_Ptr_Glob->Ptr_Comp != Next_Ptr_Glob ||
      Ptr_Glob->Discr != Ident_1 || Next_Ptr_Glob->Discr != Ident_1 ||
      Ptr_Glob->variant.var_1.Enum_Comp != Ident_3 ||
      Next_Ptr_Glob->variant.var_1.Enum_Comp != Ident_2 ||
      Ptr_Glob->variant.var_1.Int_Comp != 17 ||
      Next_Ptr_Glob->variant.var_1.Int_Comp != 18 ||
      strcmp(Ptr_Glob->variant.var_1.Str_Comp,
             "DHRYSTONE PROGRAM, SOME STRING") ||
      strcmp(Next_Ptr_Glob->variant.var_1.Str_Comp,
             "DHRYSTONE PROGRAM, SOME STRING") ||
      Int_1_Loc != 5 || Int_2_Loc != 13 || Int_3_Loc != 7 ||
      Enum_Loc != Ident_2 ||
      strcmp(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING") ||
      strcmp(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING"))
  {
    if (Integrated) report_line(1, "Final-value validation failed.");
    if (!Integrated) fprintf(stderr, "Validation FAILED. No score.\n");
    return 1;
  }
  if (!Integrated) printf("Validation PASS\n");
  User_Time = ((double)End_Time - (double)Begin_Time) / CLOCKS_PER_SEC;
  if (!Integrated) printf("Measured CPU seconds: %.6f\n", User_Time);

  if (User_Time < Too_Small_Time)
  {
    if (!Integrated) printf ("Measured time too small to obtain meaningful results\n");
    if (!Integrated) printf ("Please increase number of runs (at least 10 CPU seconds)\n");
    if (!Integrated) printf ("\n");
  }
  else
  {
    Microseconds = User_Time * Mic_secs_Per_Second / Number_Of_Runs;
    Dhrystones_Per_Second = Number_Of_Runs / User_Time;
    if (!Integrated) printf ("Microseconds for one run through Dhrystone: ");
    if (!Integrated) printf ("%6.1f \n", Microseconds);
    if (!Integrated) printf ("Dhrystones per Second:                      ");
    if (!Integrated) printf ("%6.1f \n", Dhrystones_Per_Second);
    if (!Integrated) printf("Dhrystone 2.1 DMIPS: %.3f\n", Dhrystones_Per_Second / 1757.0);
    if (!Integrated) printf ("\n");
  }
  if (Integrated)
  {
    char text[160];
    if (User_Time < Too_Small_Time)
    {
      *Run_Status = 'T';
      report_line(0, "Dhrystone 2.1: PASS, under 10 CPU seconds; score withheld.");
    }
    else
    {
      *Run_Status = 'S';
      sprintf(text, "Dhrystone 2.1: %.1f Dhrystones/s; %.3f DMIPS",
              Dhrystones_Per_Second, Dhrystones_Per_Second / 1757.0);
      report_line(0, text);
    }
    sprintf(text, "Iterations: %d; CPU seconds: %.6f; validation PASS",
            Number_Of_Runs, User_Time);
    report_line(1, text);
    report_line(2, "ILE C/400; FULL optimization; no inlining; register option off.");
    report_line(3, "CPU time from clock(); DMIPS = Dhrystones/second divided by 1757.");
    report_line(4, "Same worker and pool as disk test; CPU and storage are still shared.");
    report_line(5, "Runs after disk snapshots; excluded from their measurement windows.");
    report_line(6, "CPU/compiler result, separate from RNG overhead and disk performance.");
    report_line(7, "Neither CPU result is subtracted from disk timings.");
  }
  free(Ptr_Glob);
  free(Next_Ptr_Glob);
  return User_Time < Too_Small_Time ? 2 : 0;
}


Proc_1 (Ptr_Val_Par)
/******************/

REG Rec_Pointer Ptr_Val_Par;
    /* executed once */
{
  REG Rec_Pointer Next_Record = Ptr_Val_Par->Ptr_Comp;  
                                        /* == Ptr_Glob_Next */
  /* Local variable, initialized with Ptr_Val_Par->Ptr_Comp,    */
  /* corresponds to "rename" in Ada, "with" in Pascal           */
  
  structassign (*Ptr_Val_Par->Ptr_Comp, *Ptr_Glob); 
  Ptr_Val_Par->variant.var_1.Int_Comp = 5;
  Next_Record->variant.var_1.Int_Comp 
        = Ptr_Val_Par->variant.var_1.Int_Comp;
  Next_Record->Ptr_Comp = Ptr_Val_Par->Ptr_Comp;
  Proc_3 (&Next_Record->Ptr_Comp);
    /* Ptr_Val_Par->Ptr_Comp->Ptr_Comp 
                        == Ptr_Glob->Ptr_Comp */
  if (Next_Record->Discr == Ident_1)
    /* then, executed */
  {
    Next_Record->variant.var_1.Int_Comp = 6;
    Proc_6 (Ptr_Val_Par->variant.var_1.Enum_Comp, 
           &Next_Record->variant.var_1.Enum_Comp);
    Next_Record->Ptr_Comp = Ptr_Glob->Ptr_Comp;
    Proc_7 (Next_Record->variant.var_1.Int_Comp, 10, 
           &Next_Record->variant.var_1.Int_Comp);
  }
  else /* not executed */
    structassign (*Ptr_Val_Par, *Ptr_Val_Par->Ptr_Comp);
} /* Proc_1 */


Proc_2 (Int_Par_Ref)
/******************/
    /* executed once */
    /* *Int_Par_Ref == 1, becomes 4 */

One_Fifty   *Int_Par_Ref;
{
  One_Fifty  Int_Loc;  
  Enumeration   Enum_Loc;

  Int_Loc = *Int_Par_Ref + 10;
  do /* executed once */
    if (Ch_1_Glob == 'A')
      /* then, executed */
    {
      Int_Loc -= 1;
      *Int_Par_Ref = Int_Loc - Int_Glob;
      Enum_Loc = Ident_1;
    } /* if */
  while (Enum_Loc != Ident_1); /* true */
} /* Proc_2 */


Proc_3 (Ptr_Ref_Par)
/******************/
    /* executed once */
    /* Ptr_Ref_Par becomes Ptr_Glob */

Rec_Pointer *Ptr_Ref_Par;

{
  if (Ptr_Glob != Null)
    /* then, executed */
    *Ptr_Ref_Par = Ptr_Glob->Ptr_Comp;
  Proc_7 (10, Int_Glob, &Ptr_Glob->variant.var_1.Int_Comp);
} /* Proc_3 */


Proc_4 () /* without parameters */
/*******/
    /* executed once */
{
  Boolean Bool_Loc;

  Bool_Loc = Ch_1_Glob == 'A';
  Bool_Glob = Bool_Loc | Bool_Glob;
  Ch_2_Glob = 'B';
} /* Proc_4 */


Proc_5 () /* without parameters */
/*******/
    /* executed once */
{
  Ch_1_Glob = 'A';
  Bool_Glob = false;
} /* Proc_5 */


        /* Procedure for the assignment of structures,          */
        /* if the C compiler doesn't support this feature       */
#ifdef  NOSTRUCTASSIGN
memcpy (d, s, l)
register char   *d;
register char   *s;
register int    l;
{
        while (l--) *d++ = *s++;
}
#endif


