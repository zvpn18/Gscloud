package com.gscloud.app

import android.content.Context
import android.util.Log
import android.view.View
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.platform.PlatformView

class Media3PlayerView(
    context: Context,
    private val streamUrl: String,
    private val title: String
) : PlatformView {

    private val playerView: PlayerView = PlayerView(context)
    private val exoPlayer: ExoPlayer

    init {
        val httpDataSourceFactory = DefaultHttpDataSource.Factory()
            .setUserAgent("GSCloud/1.0 (Android Media3)")
            .setAllowCrossProtocolRedirects(true)

        val mediaSourceFactory = DefaultMediaSourceFactory(context)
            .setDataSourceFactory(httpDataSourceFactory)

        exoPlayer = ExoPlayer.Builder(context)
            .setMediaSourceFactory(mediaSourceFactory)
            .build()

        playerView.useController = true
        playerView.controllerAutoShow = true
        playerView.resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        playerView.player = exoPlayer
        playerView.keepScreenOn = true
        playerView.contentDescription = title

        if (streamUrl.isBlank()) {
            Log.e(TAG, "URL stream vuoto")
        } else {
            val builder = MediaItem.Builder().setUri(streamUrl)
            if (streamUrl.substringBefore('?').endsWith(".m3u8", ignoreCase = true)) {
                builder.setMimeType(MimeTypes.APPLICATION_M3U8)
            }
            exoPlayer.setMediaItem(builder.build())
            exoPlayer.addListener(object : Player.Listener {
                override fun onPlayerError(error: PlaybackException) {
                    // Non registrare mai l'URL: contiene le credenziali Xtream.
                    Log.e(TAG, "Playback error: ${error.errorCodeName} (${error.errorCode})", error)
                }

                override fun onPlaybackStateChanged(playbackState: Int) {
                    Log.d(TAG, "Playback state: $playbackState")
                }
            })
            exoPlayer.prepare()
            exoPlayer.playWhenReady = true
        }
    }

    override fun getView(): View = playerView

    override fun dispose() {
        playerView.player = null
        exoPlayer.release()
    }

    companion object {
        private const val TAG = "GSCloudMedia3"
    }
}
