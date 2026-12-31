global function CodeCallback_MapInit

struct {
	array<entity> moveAnimSpawns
} file

void function CodeCallback_MapInit()
{
	SetupLiveFireMaps()
	
	// worker drone model
	PrecacheModel( $"models/robots/aerial_unmanned_worker/aerial_unmanned_worker.mdl" )
	
	// note: this map has no marvin spawns, have to spawn them using idle nodes
	AddSpawnCallback_ScriptName( "marvin_idle_node", DeckSpawnMarvinForIdleNode )
	AddSpawnCallbackEditorClass( "info_target", "info_move_animation", DeckAddMoveAnimationSpawn )
	AddCallback_EntitiesDidLoad( DeckSpawnWorkerDronesForMoveAnimations )
}

entity function CreateWorkerDroneForDeck( vector pos, vector angs )
{
	entity drone = CreateWorkerDrone( TEAM_UNASSIGNED, pos, angs )
	drone.ai.killShotSound = false
	DispatchSpawn( drone )

	return drone
}

void function DeckAddMoveAnimationSpawn( entity spawnPoint )
{
	file.moveAnimSpawns.append( spawnPoint )
}

void function DeckSpawnWorkerDronesForMoveAnimations()
{
	if ( file.moveAnimSpawns.len() == 0 )
		return

	entity firstValid = null
	foreach ( entity sp in file.moveAnimSpawns )
	{
		if ( IsValid( sp ) )
		{
			firstValid = sp
			break
		}
	}

	if ( !IsValid( firstValid ) )
		return

	// Reuse a single temporary dummy drone to validate leveled_animation sequences across all info_move_animation points
	entity dummyDrone = CreateWorkerDroneForDeck( firstValid.GetOrigin(), firstValid.GetAngles() )

	foreach ( entity spawnPoint in file.moveAnimSpawns )
	{
		if ( !IsValid( spawnPoint ) || !spawnPoint.HasKey( "leveled_animation" ) )
			continue

		string animation = expect string( spawnPoint.kv.leveled_animation )
		if ( dummyDrone.Anim_HasSequence( animation ) )
		{
			entity drone = CreateWorkerDroneForDeck( spawnPoint.GetOrigin(), spawnPoint.GetAngles() )
			thread AssaultMoveTarget( drone, spawnPoint )
		}
	}

	if ( IsValid( dummyDrone ) )
		dummyDrone.Destroy()

	file.moveAnimSpawns.clear()
}

void function DeckSpawnMarvinForIdleNode( entity node )
{
	entity marvin = CreateMarvin( TEAM_UNASSIGNED, node.GetOrigin(), node.GetAngles() )
	marvin.ai.killShotSound = false
	DispatchSpawn( marvin )
	
	thread AssaultMoveTarget( marvin, node )
}