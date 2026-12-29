"""Builds the Songdrop shortcut for iPhone and iPad.

It copies songs from iCloud Drive/Songdrop/Songs into Spotify's own folder, skipping
those already there. The folders are picked when the shortcut is added, because only
the device itself can give access to them. iPhone and iPad get separate shortcuts, since
shortcuts sync between devices but each one has its own Spotify folder.
"""
import plistlib
import sys
import uuid

OBJ = "\ufffc"


def new_id():
    return str(uuid.uuid4()).upper()


def action(name, **params):
    return {"WFWorkflowActionIdentifier": f"is.workflow.actions.{name}", "WFWorkflowActionParameters": params}


def attach(value):
    return {"Value": value, "WFSerializationType": "WFTextTokenAttachment"}


def output(uid, name):
    return {"Type": "ActionOutput", "OutputUUID": uid, "OutputName": name}


def variable(name, prop=None):
    value = {"Type": "Variable", "VariableName": name}
    if prop:
        value["Aggrandizements"] = [{"Type": "WFPropertyVariableAggrandizement", "PropertyName": prop}]
    return value


def text(template, *values):
    spots = [i for i, c in enumerate(template) if c == OBJ]
    assert len(spots) == len(values)
    return {"Value": {"string": template, "attachmentsByRange": {f"{{{i}, 1}}": v for i, v in zip(spots, values)}},
            "WFSerializationType": "WFTextTokenString"}


def build():
    there, there_loop, there_end, joined, known = (new_id() for _ in range(5))
    songs, songs_loop, name, check, count, notify = (new_id() for _ in range(6))
    file_name = text(f"|{OBJ}.{OBJ}|", variable("Repeat Item", "Name"), variable("Repeat Item", "File Extension"))
    actions = [
        action("comment", WFCommentActionText="Songdrop: copies new songs from iCloud Drive into Spotify's folder on this device."),
        action("file.getfoldercontents", UUID=there),
        action("repeat.each", GroupingIdentifier=there_loop, WFControlFlowMode=0, WFInput=attach(output(there, "Folder Contents"))),
        action("gettext", WFTextActionText=file_name),
        action("repeat.each", GroupingIdentifier=there_loop, WFControlFlowMode=2, UUID=there_end),
        action("text.combine", UUID=joined, text=attach(output(there_end, "Repeat Results"))),
        # The label keeps this from being empty when Spotify's folder has no songs yet.
        action("gettext", UUID=known, WFTextActionText=text(f"Already here: {OBJ}", output(joined, "Combined Text"))),
        action("file.getfoldercontents", UUID=songs),
        action("repeat.each", GroupingIdentifier=songs_loop, WFControlFlowMode=0, WFInput=attach(output(songs, "Folder Contents"))),
        action("gettext", UUID=name, WFTextActionText=file_name),
        action("conditional", GroupingIdentifier=check, WFControlFlowMode=0, WFCondition=999,
               WFInput={"Type": "Variable", "Variable": attach(output(known, "Text"))},
               WFConditionalActionString=text(OBJ, output(name, "Text"))),
        action("documentpicker.save", WFInput=attach(variable("Repeat Item")), WFAskWhereToSave=False, WFSaveFileOverwrite=True),
        action("appendvariable", WFVariableName="Added", WFInput=attach(variable("Repeat Item"))),
        action("conditional", GroupingIdentifier=check, WFControlFlowMode=2),
        action("repeat.each", GroupingIdentifier=songs_loop, WFControlFlowMode=2),
        action("conditional", GroupingIdentifier=notify, WFControlFlowMode=0, WFCondition=100,
               WFInput={"Type": "Variable", "Variable": attach(variable("Added"))}),
        action("count", UUID=count, WFCountType="Items", Input=attach(variable("Added"))),
        action("notification", WFNotificationActionTitle="Songdrop", WFNotificationActionSound=False,
               WFNotificationActionBody=text(f"New songs in Spotify: {OBJ}", output(count, "Count"))),
        action("conditional", GroupingIdentifier=notify, WFControlFlowMode=2),
    ]
    questions = [
        (1, "Choose the Spotify folder in On My iPhone or On My iPad."),
        (7, "Choose Songdrop, then Songs, in iCloud Drive."),
        (11, "Change this from Shortcuts to the Spotify folder. New songs are saved there."),
    ]
    assert actions[1]["WFWorkflowActionIdentifier"].endswith("getfoldercontents")
    assert actions[7]["WFWorkflowActionIdentifier"].endswith("getfoldercontents")
    assert actions[11]["WFWorkflowActionIdentifier"].endswith("documentpicker.save")
    return {
        "WFWorkflowActions": actions,
        "WFWorkflowClientVersion": "2607.0.5",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowIcon": {"WFWorkflowIconGlyphNumber": 59511, "WFWorkflowIconStartColor": 4282601983},
        "WFWorkflowImportQuestions": [
            {"ActionIndex": index, "Category": "Parameter", "ParameterKey": "WFFolder", "Text": question, "DefaultValue": ""}
            for index, question in questions
        ],
        "WFWorkflowInputContentItemClasses": [],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowTypes": [],
        "WFQuickActionSurfaces": [],
    }


if __name__ == "__main__":
    with open(sys.argv[1], "wb") as file:
        plistlib.dump(build(), file, fmt=plistlib.FMT_BINARY)
